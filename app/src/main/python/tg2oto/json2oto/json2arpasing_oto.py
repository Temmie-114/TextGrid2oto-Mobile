import json

from tg2oto.json2oto.oto_dedup import dedup_oto
from tg2oto.oto.oto_fmt import convert_line
import re

# ARPAsing 的静音音素除 UTAU 惯用的 R/SP/AP 外，录音清单里普遍写作 sil。
# 之前只按用户传进来的 ignore 判边界，默认 ignore=R,SP,AP 时 sil 不被识别：
# 句首那条「- X」生成不出来，句末还会输出「k sil」而不是规范要求的「k -」。
_BND = ("r", "sp", "ap", "sil", "-")   # 与 _norm_phone 的输出一致（小写）

# ARPAbet 的习惯写法是大写带重音数字（AH0、K、IH1），而 OpenUtau 的英文
# ARPAsing 音素器（ArpabetG2p）在输出音素前统一做了 ToLowerInvariant 和
# RemoveTailDigits，送出来的是 "ah"、"k"、"ih"。而 ClassicSinger 的别名表
# 是 Dictionary<string, UOto> + TryGetValue，**区分大小写**的精确匹配，
# 所以 oto 里写 "K AH" 时音素器送来的 "k ah" 一条都命中不了，表现为
# 「别名生成了但音素器不读」。这里按 OpenUtau 的归一化处理再拼别名。
_STRESS_RE = re.compile(r"[0-9]+$")


def _norm_phone(text):
    """小写 + 去掉尾部重音数字，与 ArpabetG2p 的归一化一致。"""
    return _STRESS_RE.sub("", str(text).strip().lower())



#将json转换为oto
#文件名=别名,左边界,固定,右边界（负值）,预发声,交叉
#autio_name=phone_name,left,fixed,right（负值）,Prevoice,cross
#CV(V),VC(VV)(VR),-CV（-V）

# OpenUtau 的 Worldline 渲染把负 cutoff 读成「offset 之后的长度」：
#   srcEndMs = -item.cutoff + item.offset   （VoicebankErrorChecker 里也是 Offset - Cutoff）
# 传统读法则把它当成「从文件末尾往前留的空白」。两种读法都要求
# offset < end <= 文件长度，而且 end 至少要跨过一帧，否则 SynthSegment 会抛
# CutOffBeforeOffsetError（界面提示「Oto error: cutoff before offset」）。
_MIN_KEEP_MS = 30.0


def _fix_cutoff(left, right, total_ms):
    """把 offset / 右侧留白夹进合法区间，避免 cutoff 落到 offset 之前。"""
    if total_ms and total_ms > 0:
        left = min(max(left, 0.0), max(0.0, total_ms - _MIN_KEEP_MS - 2.0))
        hi = max(_MIN_KEEP_MS, total_ms - left - 2.0)
    else:
        left = max(left, 0.0)
        hi = None
    right = max(right, _MIN_KEEP_MS)
    if hi is not None:
        right = min(right, hi)
    return left, right


def presamp_read(presamps_path):
    V = {}
    with open(presamps_path, 'r',encoding='utf-8') as file:
        ini_text = file.read()
        # 提取 [VOWEL] 部分
        # 提取 [VOWEL] 部分
        vowel_match = re.search(r'\[VOWEL\](.*?)\[', ini_text, re.DOTALL)
        vowels = vowel_match.group(1).strip()
        # print(vowels)
        # 提取 [CONSONANT] 部分
        # consonant_match = re.search(r'\[CONSONANT\](.*?)\[', ini_text, re.DOTALL)
        # consonants = consonant_match.group(1).strip()
        # print(consonants)
    for vowel in vowels.split('\n'):
        if vowel == '':
            continue
        v = vowel.split('=')[0]
        for v0 in vowel.split('=')[2].split(','):
            V[v0]=v
            # ARPAbet 习惯写大写（AH、K、IH），而英文 presamp 表普遍是小写（ah、k、ih）。
            # 对齐模型输出的音素大小写不由这里决定，两种写法都登记一份，
            # 否则整份表一条都匹配不上、cv/vc 两个 ini 全空。
            V.setdefault(v0.lower(), v)
            V.setdefault(v0.upper(), v)
    # print(V)
    return V

def json2cvoto(cv_data,sum,ignore):
    oto = []
    for audio_file, data in cv_data.items():
        autio_name = audio_file[:-4] if str(audio_file).lower().endswith(".wav") else audio_file
        phones = data.get('phones', {})
        long = data.get('long', [])
        try:
            total_ms = max(float(p['xmax']) for p in phones.values()) * 1000.0
        except Exception:
            total_ms = 0.0
        if not phones:
            continue

        sorted_phones = sorted(phones.items(), key=lambda x: int(x[0]))
        i = 0

        while i < len(sorted_phones)-1:
            key, cont = sorted_phones[i]
            key1, cont2 = sorted_phones[i + 1]
            # -CV规则
            t0 = _norm_phone(cont['text'])
            t1 = _norm_phone(cont2['text'])
            if (t0 in ignore or t0 in _BND) and not (t1 in ignore or t1 in _BND):
                phone_name = '- ' + t1
                # autio_name=phone_name,left,fixed,right（负值）,Prevoice,cross
                left = float(cont2['xmin'])*1000/sum[0]

                Prevoice = (float(cont2['middle']) - float(cont2['xmin'])) * 1000 / sum[3]
                #右线占比
                right = (float(cont2['xmax'])-float(cont2['middle']))*1000/sum[2] + Prevoice
                # 固定的占比
                if sum[1] ==0:
                    fixed = Prevoice
                else:
                    fixed = Prevoice+(right-Prevoice)/sum[1]
                cross = float(Prevoice)/sum[4]
                i+=2
                # print(f"{autio_name}.wav={phone_name},{left},{fixed},-{right},{Prevoice},{cross}\n")
                left, right = _fix_cutoff(left, right, total_ms)
                oto.append(f"{autio_name}.wav={phone_name},{left},{fixed},-{right},{Prevoice},{cross}\n")
                continue
            # #CV规则
            # phone_name =cont['text']
            # # autio_name=phone_name,left,fixed,right（负值）,Prevoice,cross
            # left = float(cont['xmin']) * 1000 / sum[0]
            #
            # Prevoice = (float(cont['middle'])- float(cont['xmin'])) * 1000 / sum[3]
            # # 右线占比
            # right = (float(cont['xmax']) - float(cont['middle'])) * 1000 / sum[2] + Prevoice
            # # 固定的占比
            # if sum[1] == 0:
            #     fixed = Prevoice
            # else:
            #     fixed = Prevoice+(right-Prevoice)/sum[1]
            # cross = float(Prevoice) / sum[4]
            i += 1
            #
            # oto.append(f"{autio_name}.wav={phone_name},{left},{fixed},-{right},{Prevoice},{cross}\n")

    return oto

def json2VCVoto(cv_data,CV_V,sum,ignore):
    oto = []
    for audio_file, data in cv_data.items():
        autio_name = audio_file[:-4] if str(audio_file).lower().endswith(".wav") else audio_file
        phones = data.get('phones', {})
        long = data.get('long', [])
        try:
            total_ms = max(float(p['xmax']) for p in phones.values()) * 1000.0
        except Exception:
            total_ms = 0.0
        if not phones:
            continue
        sorted_phones = sorted(phones.items(), key=lambda x: int(x[0]))
        i = 0
        while i < len(sorted_phones)-1:
            key, cont = sorted_phones[i]
            key1, cont1 = sorted_phones[i + 1]
            t0 = _norm_phone(cont['text'])
            t1 = _norm_phone(cont1['text'])
            if t0 in ignore or t0 in _BND:
                i+=1
                continue
            elif (t1 in ignore or t1 in _BND) and t0 in CV_V:
                if t1 in _BND:
                    t1 = '-'
                # 别名必须用归一化后的小写音素，理由见文件顶部 _norm_phone 的注释。
                phone_name = t0 + ' ' + t1
                # autio_name=phone_name,left,fixed,right（负值）,Prevoice,cross
                left = float(cont["middle"]) * 1000 + ((float(cont['xmax']) - float(cont['middle'])) * 1000 / sum[0])
                # 右线占比
                Prevoice = float(cont1['middle']) * 1000 - left / sum[3]
                right = (float(cont1['xmax'])-float(cont1['middle']))*1000/sum[2] + Prevoice
                # 固定的占比
                if sum[1] ==0:
                    fixed = Prevoice
                else:
                    fixed = Prevoice + (float(cont1['xmax']) - float(cont1['middle'])) * 1000 / sum[1]
                cross = (float(cont['xmax']) - float(cont['middle'])) * 1000 / sum[4]
                i += 1
                # print(f"{autio_name}.wav={phone_name},{left},{fixed},-{right},{Prevoice},{cross}\n")
                left, right = _fix_cutoff(left, right, total_ms)
                oto.append(f"{autio_name}.wav={phone_name},{left},{fixed},-{right},{Prevoice},{cross}\n")
            elif t0 in CV_V and t1 in CV_V:
                # 别名必须用归一化后的小写音素，理由见文件顶部 _norm_phone 的注释。
                phone_name = t0 + ' ' + t1
                # autio_name=phone_name,left,fixed,right（负值）,Prevoice,cross
                left = float(cont["middle"]) * 1000 + ((float(cont['xmax']) - float(cont['middle'])) * 1000 / sum[0])
                # 右线占比
                Prevoice = float(cont1['middle']) * 1000 - left / sum[3]
                right = (float(cont1['xmax'])-float(cont1['middle']))*1000/sum[2] + Prevoice
                # 固定的占比
                if sum[1] ==0:
                    fixed = Prevoice
                else:
                    fixed = Prevoice + (float(cont1['xmax']) - float(cont1['middle'])) * 1000 / sum[1]
                cross =(float(cont['xmax']) - float(cont['middle'])) *1000 / sum[4]
                i += 1
                left, right = _fix_cutoff(left, right, total_ms)
                oto.append(f"{autio_name}.wav={phone_name},{left},{fixed},-{right},{Prevoice},{cross}\n")

            else:
                i+=1
                continue
    return oto

def run(presamp_path,word_phone_json,wav_path,cv_sum,vc_sum,vv_sum,ignore):
    ignore = [_norm_phone(x) for x in ignore.split(',')]
    CV_V = presamp_read(presamp_path)
    CV_V['R']='R'
    print(CV_V)
    # with open(utau_phone_json, 'r', encoding='utf-8') as f:
    #     vc_data = json.load(f)
    with open(word_phone_json, 'r', encoding='utf-8') as f:
        cv_data = json.load(f)
    oto = dedup_oto(json2cvoto(cv_data,cv_sum,ignore))
    # print(oto)
    with open(wav_path+'/cv_oto.ini', 'w', encoding='utf-8') as f:
        for i in oto:
            f.write(convert_line(i))
        print('cv_oto.ini生成成功')
    oto = dedup_oto(json2VCVoto(cv_data,CV_V, vc_sum,ignore))
    # print(oto)
    with open(wav_path+'/vc_oto.ini', 'w', encoding='utf-8') as f:
        for i in oto:
            f.write(convert_line(i))
        print('vc_oto.ini生成成功')


if __name__ == '__main__':
    # presamp_path = 'risku中文CVVCpresamp.ini'
    # utau_phone = 'G:/编程/utau自动标注/F3/TextGrid/json/utau_phone.json'
    # word_phone_json = 'G:/编程/utau自动标注/F3/TextGrid/json/word_phone.json'
    # wav_path = 'G:/编程/utau自动标注/F3'

    # presamp_path = 'presamp/樗儿式中文VCV-presamp.ini'
    # utau_phone = 'E:\\OpenUtau\\Singers\空气音中文VCV_自动oto测试/VCV/TextGrid/json/utau_phone.json'
    # word_phone_json = 'E:\\OpenUtau\\Singers\空气音中文VCV_自动oto测试/VCV/TextGrid/json/word_phone.json'
    # wav_path = 'E:\\OpenUtau\\Singers\空气音中文VCV_自动oto测试\VCV'

    presamp_path = r'F:\Textgrid2oto4\presamp\jp-hira-presamp.ini'
    word_phone_json = r'E:\OpenUtau\Singers\BaiNi_JP_VCV_0.1\1.C3/TextGrid/json/word_phone.json'
    wav_path = r'E:\OpenUtau\Singers\BaiNi_JP_VCV_0.1\1.C3'

    #-CV和CV规则：左线占比,固定的占比,右线占比,预发声不变,交叉占比
    cv_sum = [1,3,1.5,1,2]
    #VC和VV规则：左线占比,固定的占比,右线占比,预发声不变,交叉占比
    vc_sum=[1,3,1.5,1,2]
    vv_sum=[0,0,0,0,0]
    run(presamp_path,word_phone_json,wav_path,cv_sum,vc_sum,vv_sum)
