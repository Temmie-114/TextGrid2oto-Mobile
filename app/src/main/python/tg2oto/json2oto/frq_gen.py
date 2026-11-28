import os
import numpy as np

# UTAU / OpenUtau 的频率表（.frq）二进制格式：
#   "FREQ0003"                     8 字节魔数（不是 9：原注释写错过，照 9 解析会整体错位）
#   uint32 LE   hop                每帧对应的采样点数，UTAU 固定 256
#   float64 LE  平均 f0            读方只用来做基准
#   16 字节     生成者签名          任意填充，读取时忽略
#   uint32 LE   帧数
#   帧数据      [f0 float64, 音量 float64] × 帧数，交错存放
# 帧距 = hop / 采样率，44100Hz 下约 5.8ms。
#
# 注：OpenUtau 也能直接读这种格式，所以在 App 里生成后不需要再跑一遍 resampler。

HOP = 256
SIG = b"PyRwu           "  # 16 字节，与社区实现一致


def frame_count(n_samples, hop=HOP):
    return max(1, int(n_samples) // hop)


def write_frq(path, f0, amp, hop=HOP):
    """f0 / amp 必须是等长的逐帧数组（帧距 hop 个采样点）。"""
    f0 = np.asarray(f0, dtype=np.float64)
    amp = np.asarray(amp, dtype=np.float64)
    if f0.shape[0] != amp.shape[0]:
        raise ValueError("f0 与音量帧数不一致")
    # 只对有声帧求平均，与 OpenUtau Frq.Build 的 f0.Where(f => f > 0).Average() 一致
    avg = float(f0[f0 > 0].mean()) if (f0 > 0).any() else 0.0
    with open(path, "wb") as fw:
        fw.write(b"FREQ0003")
        fw.write(int(hop).to_bytes(4, "little"))
        fw.write(np.array(avg, dtype=np.float64).tobytes())
        fw.write(SIG)
        fw.write(int(f0.shape[0]).to_bytes(4, "little"))
        fw.write(np.concatenate([[f0], [amp]]).T.astype(np.float64).tobytes())


def verify_frq(path, hop=HOP, expect_frames=None):
    """按 OpenUtau Frq.Load 的读法把刚写出的文件重读一遍。

    返回 None 表示通过，否则返回一句错因。这一步是为了不再靠猜：读方只会
    在「文件名对、内容不对」时才抛 header 错误，所以写坏的文件必须自己发现
    并删掉，否则 OpenUtau 打开就是 "FREQ0003 header not found."。
    """
    try:
        with open(path, "rb") as f:
            data = f.read()
    except Exception as e:
        return f"读不回来: {e}"
    if len(data) < 40:
        return f"只有 {len(data)} 字节，头都不完整"
    if data[:8] != b"FREQ0003":
        return f"魔数是 {data[:8]!r}，不是 FREQ0003"
    if int.from_bytes(data[8:12], "little") != hop:
        return f"hop 是 {int.from_bytes(data[8:12], 'little')}，不是 {hop}"
    n = int.from_bytes(data[36:40], "little")
    if expect_frames is not None and n != expect_frames:
        return f"帧数是 {n}，应为 {expect_frames}"
    if len(data) != 40 + n * 16:
        return f"字节数 {len(data)} 与 40+{n}*16 = {40 + n * 16} 不符"
    frames = np.frombuffer(data[40:], dtype="<f8").reshape(-1, 2)
    if not np.isfinite(frames).all():
        return "帧数据里有 NaN/Inf"
    return None


def resample_to_hop(f0, src_period_ms, n_samples, hop=HOP, sr=44100):
    """把等间隔的 f0 序列插值到 .frq 的帧网格上。

    src_period_ms 是原序列每帧的毫秒数（RMVPE 一般 10ms）。
    末尾多出来的帧沿用最后一个值，静音段（f0=0）原样保留成 0。
    """
    n = frame_count(n_samples, hop)
    if n <= 0:
        return np.zeros(1), np.zeros(1)
    # 目标帧中心时间（毫秒）
    t_dst = (np.arange(n) + 0.5) * (hop / float(sr)) * 1000.0
    t_src = (np.arange(len(f0)) + 0.5) * float(src_period_ms)
    if len(f0) == 0:
        return np.zeros(n), np.zeros(n)
    val = np.interp(t_dst, t_src, np.asarray(f0, dtype=np.float64))
    # 插值会把 f0=0 的静音段拖出非零值；凡两端都是 0 的区间强制归零
    zero = (np.asarray(f0) <= 0)
    if zero.any():
        zv = np.interp(t_dst, t_src, zero.astype(np.float64))
        val[zv > 0.99] = 0.0
    return val, np.zeros(n)


def _read_wav(path):
    """返回 (单声道 float32 样本, 采样率)。用标准库 wave，避免引入额外依赖。"""
    import wave
    with wave.open(path, "rb") as w:
        sr = w.getframerate()
        nch = w.getnchannels()
        sw = w.getsampwidth()
        raw = w.readframes(w.getnframes())
    if sw == 2:
        x = np.frombuffer(raw, dtype=np.int16).astype(np.float32) / 32768.0
    elif sw == 1:
        x = (np.frombuffer(raw, dtype=np.uint8).astype(np.float32) - 128.0) / 128.0
    elif sw == 4:
        x = np.frombuffer(raw, dtype=np.int32).astype(np.float32) / 2147483648.0
    elif sw == 3:
        b = np.frombuffer(raw, dtype=np.uint8).reshape(-1, 3).astype(np.int32)
        v = (b[:, 2] << 16) | (b[:, 1] << 8) | b[:, 0]
        v = np.where(v >= 0x800000, v - 0x1000000, v)
        x = v.astype(np.float32) / 8388608.0
    else:
        raise ValueError(f"不支持的位深: {sw * 8} bit")
    if nch > 1:
        x = x.reshape(-1, nch).mean(axis=1)
    return x, sr


def generate_for_dir(wav_dir, model_path, threads=2, log=print, should_stop=None,
                     progress=None, workers=None):
    """对目录下每个 .wav 生成同名 .frq。返回 (成功数, 失败数)。

    threads  给 ONNX Runtime 的 intra-op 线程数；
    workers  同时处理几个文件，默认与 threads 相同。两者不设成相乘，
    因为 ORT 的线程池是共享的，手机上开太多线程只会互相抢核。
    """
    from concurrent.futures import ThreadPoolExecutor, as_completed
    from tg2oto.inference.rmvpe_infer import RMVPE, resample, FRAME_MS

    files = []
    for _root, _dirs, _names in os.walk(wav_dir):
        for _n in _names:
            if _n.lower().endswith(".wav"):
                files.append(os.path.join(_root, _n))
    files.sort()
    log(f"[frq] 目录 {wav_dir} 下找到 {len(files)} 个 wav")
    if not files:
        try:
            _sample = sorted(os.listdir(wav_dir))[:6]
        except Exception:
            _sample = []
        log(f"[frq] 没有 wav，目录内容示例：{_sample}")
        return 0, 0

    model = RMVPE(model_path, threads=threads)
    total = len(files)
    w = max(1, min(int(workers or threads or 1), total))
    log(f"[frq] 同时处理 {w} 个文件，每个文件 {max(1, int(threads))} 个 ORT 线程")

    def _one(f):
        x, sr = _read_wav(f)
        if x.size == 0:
            raise ValueError("空音频")
        # OpenUtau / UTAU 一律按 44100Hz 解释 frq 的帧网格（Frq 里写死
        # wavSampleRate = 44100）。非 44.1k 的 wav 不重采样的话，帧序号和
        # 时间对不上，读进去的音高曲线会被整体拉伸或压缩。
        if sr != 44100:
            n_out = max(1, int(round(x.size * 44100.0 / sr)))
            xi = np.interp(np.arange(n_out) * (sr / 44100.0), np.arange(x.size), x)
            x = xi.astype(np.float32)
            sr = 44100
        f0, _conf = model.f0(resample(x, sr))
        n = frame_count(x.size, HOP)
        f0r, _ = resample_to_hop(f0, FRAME_MS, x.size, hop=HOP, sr=sr)
        # 音量必须按帧求平均绝对值。原来逐帧 np.average，一段 40 秒的音频
        # 要跑一万多次 Python 调用，既慢又让取消看起来很迟钝；这里一次性向量化。
        a = np.abs(x)
        need = n * HOP
        if a.size < need:
            a = np.pad(a, (0, need - a.size))
        # 音量按 OpenUtau 的量纲存：sum|samples| * 2^15 / count，即 int16 刻度。
        # 存成 0..1 的浮点原值会小 32768 倍，任何拿 amp 判断音量的读取方都会当成静音。
        amp = (a[:need].reshape(n, HOP).mean(axis=1) * 32768.0).astype(np.float64)
        # 命名：UTAU / OpenUtau 的正式约定是「xxx.wav → xxx_wav.frq」。
        # OpenUtau 的 VoicebankFiles.GetFrqFile 就是把扩展名的点换成下划线再加
        # .frq（ext.Replace('.', '_') + ".frq"），它只会去找 _wav.frq，
        # 只写 xxx.frq 的话 frq 生成了却永远不会被读，表现为「拉了没效果」。
        # 两份都写：_wav.frq 给 OpenUtau / UTAU，.frq 留给按扩展名替换命名的工具。
        base, ext = os.path.splitext(f)
        out = base + ext.replace(".", "_") + ".frq"
        alt = base + ".frq"
        write_frq(out, f0r[:n], amp, hop=HOP)
        write_frq(alt, f0r[:n], amp, hop=HOP)
        # 写完立刻按读方的方式验一遍；不合格就删掉，宁可让 OpenUtau 找不到
        # 文件（静默跳过），也不要留一个打不开的坏文件天天弹 header 错误。
        for _p in (out, alt):
            _why = verify_frq(_p, HOP, n)
            if _why:
                for _q in (out, alt):
                    try:
                        os.remove(_q)
                    except OSError:
                        pass
                raise RuntimeError(f"frq 自检不通过（已删除）：{_why}")
        return out

    done = ok = fail = 0
    pool = ThreadPoolExecutor(max_workers=w)
    cancelled = False
    try:
        futs = {pool.submit(_one, f): f for f in files}
        for fut in as_completed(futs):
            # 每个文件完成时检查一次取消：未开始的任务被撤掉，
            # 已经在跑的那个会收尾（ORT 的一次 Run 没法从外部打断），
            # 但不会再把后面几十个文件一个个排下去。
            if should_stop is not None and should_stop():
                for _p in futs:
                    _p.cancel()
                cancelled = True
                break
            f = futs[fut]
            done += 1
            try:
                out = fut.result()
                ok += 1
                log(f"[frq] [{done}/{total}] {os.path.basename(f)} → {os.path.basename(out)}")
            except Exception as e:
                fail += 1
                log(f"[frq] [{done}/{total}] {os.path.basename(f)} 失败: {e}")
            if progress is not None:
                try:
                    progress(min(1.0, done / float(total)))
                except Exception:
                    pass
    finally:
        # wait=False：不要让取消按钮等那批已提交的任务全部跑完
        pool.shutdown(wait=False)
    if cancelled:
        log(f"[frq] 已取消，已完成 {done}/{total}")
        return ok, fail
    log(f"[frq] 完成：成功 {ok}，失败 {fail}")
    return ok, fail
