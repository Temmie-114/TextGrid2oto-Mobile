package com.tg2oto.mobile.ui.screens

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.tg2oto.mobile.R
import com.tg2oto.mobile.ui.AppViewModel
import com.tg2oto.mobile.ui.components.FileField
import com.tg2oto.mobile.ui.components.FolderField
import com.tg2oto.mobile.ui.components.RunBar
import com.tg2oto.mobile.ui.components.ScreenColumn
import com.tg2oto.mobile.ui.components.DropdownField
import com.tg2oto.mobile.ui.components.SectionCard
import com.tg2oto.mobile.ui.components.SegmentedRow
import com.tg2oto.mobile.ui.components.TextFieldSimple
import com.tg2oto.mobile.ui.components.SwitchRow
import com.tg2oto.mobile.util.rememberFilePathPicker
import com.tg2oto.mobile.util.rememberFolderPicker
import org.json.JSONObject
import com.tg2oto.mobile.ui.i18n.L
import java.io.File

// 官方 config/run-config-*.txt 的默认参数，按录制方式区分：
// 每项依次是 左边界 / 固定 / 右边界 / 预发声 / 交叉
private val CV_PARAMS: Map<String, String> = mapOf(
    "CVVC" to "1,3,1.5,1,2", "VCV" to "1,3,1.5,1,2",
    "CV" to "1,3,1,1,2", "ARPASING" to "1,3,1.5,1,2",
    "CVV" to "1,3,1,1,2", "PHONE" to "40,5,1,60,10",
)
private val VC_PARAMS: Map<String, String> = mapOf(
    "CVVC" to "3,0,2,1,2", "VCV" to "3,3,1.5,1,3,3",
    "CV" to "5,0,2,1,2", "ARPASING" to "3,0,2,1,2",
    "CVV" to "5,0,2,1,2",
)
private val VV_PARAMS: Map<String, String> = mapOf(
    "CVVC" to "3,3,1.5,1,3", "VCV" to "0,0,0,0,0",
    "CV" to "0,0,0,0,0", "ARPASING" to "3,3,1.5,1,1.5",
    "CVV" to "0,0,0,0,0", "PHONE" to "30,20,0.5,0,30",
)

@Composable
fun OtoScreen(vm: AppViewModel) {
    var wavDir by remember { mutableStateOf(vm.defaultDir()) }
    var presamp by remember { mutableStateOf(vm.defaultPresamp()) }
    var mode by remember { mutableStateOf("CVVC") }
    var cvParams by remember { mutableStateOf("1,3,1.5,1,2") }
    var vcParams by remember { mutableStateOf(VC_PARAMS["CVVC"] ?: "3,0,2,1,3") }
    var vvParams by remember { mutableStateOf(VV_PARAMS["CVVC"] ?: "3,3,1.5,1,3") }
    // 位序规范：一个下拉同时管「第 3/5 位怎么写」和「cutoff 从哪起算」。
    // 原来这是两个独立开关（cutoff 按文件末尾算 / 输出原版 UTAU 兼容位序），
    // 都在改同一组字段的正负与含义，撞在一起时用户没法判断哪个在起作用；
    // 而且前者在 CVVC 下压根不生效。
    var otoSpec by remember { mutableStateOf(0) }   // 0=ou 1=utau 2=ou_end
    // 句首衔接：一个下拉管句首「- X」到下一条 VCV 条目之间的空档。
    // 原来「句首 cutoff 延伸到下一音节」和「首音前探」是两个开关，修的是同一件事。
    var initialJoin by remember { mutableStateOf(0) }  // 0=off 1=extend 2=prefetch
    // 句首辅音常被对齐判给前面的 R/SP 段，offset 落在辅音之后；prefetch 时把 offset 往前探几毫秒收回来
    var initialPrefetch by remember { mutableStateOf("30") }
    // 生成 oto 时顺带写一份与产物自洽的 presamp.ini。
    // OpenUtau 的 ZH CVVC 音素器只从音源目录读这张表，缺了就让所有音符退化成
    // 句首条目「- X」，一条衔接都不生成，而且不报错。
    var writePresamp by remember { mutableStateOf(true) }
    var cvRepeat by remember { mutableStateOf("1") }
    var vcRepeat by remember { mutableStateOf("1") }
    var ignore by remember { mutableStateOf("") }
    var template by remember { mutableStateOf("") }
    var encoding by remember { mutableStateOf("UTF-8") }
    var cover by remember { mutableStateOf("y") }
    var pitch by remember { mutableStateOf("") }

    val running by vm.running.collectAsState()
    val presets by vm.presets.collectAsState()
    val picker = rememberFolderPicker { wavDir = it; vm.rememberDir(it) }
    val tplPicker = rememberFilePathPicker { template = it }
    var showPresamp by remember { mutableStateOf(false) }
    // 导入自定义 presamp.ini：选中后会复制到应用私有目录，
    // 这里存绝对路径，runner 侧见到绝对路径就直接用，不再拼内置目录。
    val presampPicker = rememberFilePathPicker { presamp = it; vm.rememberPresamp(it) }

    ScreenColumn {
        Text(L.s("④ 生成 oto.ini"), style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
        Text(
            L.s("读取 json 里的音素边界，按 CV / CVVC / VCV / ARPAsing / C+V 规则生成 oto.ini。"),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant
        )

        SectionCard(L.s("输入")) {
            FolderField(L.s("录音文件夹"), wavDir, { wavDir = it }, { picker.launch(null) })
            Text(
                L.s("需要该目录下已有 json/word_phone.json（由上一步生成）。"),
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            OutlinedButton(onClick = { showPresamp = true }, modifier = Modifier.fillMaxWidth()) {
                Icon(painterResource(R.drawable.ic_ms_subtitles), null, Modifier.size(18.dp))
                Spacer(Modifier.size(8.dp))
                Text(
                    when {
                        presamp.isBlank() -> L.s("选择 presamp 规则")
                        presamp.startsWith("/") -> java.io.File(presamp).name
                        else -> presamp
                    },
                    fontSize = 13.sp,
                    modifier = Modifier.weight(1f)
                )
                Icon(painterResource(R.drawable.ic_ms_expand_more), null, Modifier.size(18.dp))
            }
            DropdownMenu(expanded = showPresamp, onDismissRequest = { showPresamp = false }) {
                presets.presamp.forEach { name ->
                    DropdownMenuItem(
                        text = { Text(name, fontSize = 12.sp) },
                        onClick = {
                            presamp = name
                            vm.rememberPresamp("")
                            showPresamp = false
                        }
                    )
                }
                if (presets.presamp.isEmpty()) {
                    DropdownMenuItem(text = { Text(L.s("内置 presamp 尚未加载"), fontSize = 12.sp) }, onClick = {})
                }
                DropdownMenuItem(
                    text = { Text(L.s("导入自定义 presamp.ini…"), fontSize = 12.sp) },
                    onClick = {
                        showPresamp = false
                        presampPicker.launch(arrayOf("*/*"))
                    }
                )
            }
        }

        SectionCard(L.s("录音方案")) {
            SegmentedRow(
                options = listOf(
                    "CVVC" to "CVVC",
                    "VCV" to "VCV",
                    "CVV" to "CVV",
                    "ARPASING" to "ARPAsing",
                    "PHONE" to "C+V"
                ),
                selected = mode,
                onSelect = { m ->
                    mode = m
                    CV_PARAMS[m]?.let { cvParams = it }
                    VC_PARAMS[m]?.let { vcParams = it }
                    VV_PARAMS[m]?.let { vvParams = it }
                }
            )
            Text(
                L.s("需要与录制方式一致，否则 oto 参数会错位。"),
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
        }

        SectionCard(L.s("oto 参数")) {
            if (mode == "PHONE") {
                // C+V 是逐音素条目，五条线没法用「中点比例」表达，改用毫秒偏移
                Text(
                    L.s("C+V 模式：CV 框填辅音、VV 框填元音，VC 框不用。每组五个数依次是" +
                        "前留(ms) / 预发声偏移(ms) / 重叠比 / 固定长度(ms) / 尾巴(ms)。"),
                    fontSize = 11.sp
                )
                TextFieldSimple("CV（辅音）", cvParams, { cvParams = it })
                TextFieldSimple("VV（元音）", vvParams, { vvParams = it })
            } else {
                Text(L.s("CV 参数（左边界 / 固定 / 右边界 / 预发声 / 交叉）"), fontSize = 11.sp)
                TextFieldSimple("CV", cvParams, { cvParams = it })
                Text(L.s("VC 参数（左边界 / 固定 / 右边界 / 预发声 / 交叉）"), fontSize = 11.sp)
                TextFieldSimple("VC", vcParams, { vcParams = it })
                Text(L.s("VV 参数（左边界 / 固定 / 右边界 / 预发声 / 交叉）"), fontSize = 11.sp)
                TextFieldSimple("VV", vvParams, { vvParams = it })
            }
            val specOptions = listOf(
                L.s("OpenUtau（推荐）"),
                L.s("原版 UTAU"),
                L.s("OpenUtau + cutoff 倒算"),
            )
            DropdownField(
                label = L.s("位序规范"),
                value = specOptions[otoSpec],
                options = specOptions,
                onSelect = { s -> otoSpec = specOptions.indexOf(s).coerceAtLeast(0) }
            )
            Text(
                L.s("同时决定第 3/5 位怎么写、以及 cutoff 从哪起算，原来这是两个开关。") +
                    L.s("「OpenUtau」：第 3 位写右边界负值、第 5 位写交叉正数，cutoff 从 offset 起算。") +
                    L.s("「原版 UTAU」：第 3 位换成正的 overlap、第 5 位换成负的 cutoff；") +
                    L.s("在原版 UTAU 里音头或结尾被切坏时选它。") +
                    L.s("「OpenUtau + cutoff 倒算」：位序同第一项，但 cutoff 从音频末尾倒算，") +
                    L.s("OpenUtau 里采样被带出前一个母音（例如 a て 只剩 a）时选它。") +
                    L.s("注：倒算只在 VCV / CVV 下生效，其它方案会自动退回按 offset 算并打日志。") +
                    L.s("C+V 模式本来就按 UTAU 标准公式算，不受此项影响。"),
                fontSize = 11.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            val joinOptions = listOf(
                L.s("按官方公式（无补偿）"),
                L.s("拉长 cutoff 接到下一音节"),
                L.s("音头前移若干毫秒"),
            )
            DropdownField(
                label = L.s("句首衔接"),
                value = joinOptions[initialJoin],
                options = joinOptions,
                onSelect = { s -> initialJoin = joinOptions.indexOf(s).coerceAtLeast(0) }
            )
            Text(
                L.s("官方公式下句首「- X」的播放区间常常够不到第一条 VCV 条目，中间留空档，听感像被切开。") +
                    L.s("「拉长 cutoff」：把句首条目直接接到下一条的起点，消除 10~170ms 空档，") +
                    L.s("数值会比官方公式长一截。「音头前移」：offset 往前挪几毫秒、preutterance 同步加等长，") +
                    L.s("音头位置不变，适合句首辅音被对齐判给前面 R/SP 段、只剩元音的情况。"),
                fontSize = 11.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant
            )
            if (initialJoin == 2) {
                TextFieldSimple(L.s("前移量 (ms)"), initialPrefetch, { initialPrefetch = it })
                Text(
                    L.s("填 20~50 试试；0 等于按官方公式。"),
                    fontSize = 11.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                TextFieldSimple(L.s("CV 重复次数"), cvRepeat, { cvRepeat = it })
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                TextFieldSimple(L.s("VC 重复次数"), vcRepeat, { vcRepeat = it })
            }
            TextFieldSimple(L.s("忽略音素"), ignore, { ignore = it }, "AP,EP,SP")
        }

        SectionCard(L.s("输出")) {
            FileField(L.s("模板 oto.ini（可选）"), template, { template = it }) { tplPicker.launch(arrayOf("*/*")) }
            SwitchRow(
                L.s("同时生成 presamp.ini"),
                L.s("OpenUtau 的中文 CVVC 音素器只从音源目录读这张表。缺了它，") +
                    L.s("所有音符都会退化成句首条目「- X」，一条衔接音素都不生成，而且不报任何错。") +
                    L.s("写出的韵母/声母名直接取自本次产物，自动与 oto 别名对齐；") +
                    L.s("目录里原有 presamp.ini 会先备份成 presamp.ini.bak。") +
                    L.s("只在 CVVC / CVV 下有意义，其它方案不写。"),
                writePresamp
            ) { writePresamp = it }
            DropdownField(
                label = L.s("编码"),
                value = encoding,
                options = listOf("UTF-8", "GBK", "GB18030", "SHIFT-JIS", "BIG5", "UTF-16LE"),
                onSelect = { encoding = it }
            )
            TextFieldSimple("cover", cover, { cover = it }, "y")
            Text(L.s("cover：y 覆盖原 oto.ini；m 追加到末尾；其它值不覆盖，结果另存为 oto_01.ini。" +
                "同一目录反复生成时，非 y 会一直产出新文件而原 oto.ini 不变。"),
                style = MaterialTheme.typography.bodySmall)
            TextFieldSimple(L.s("pitch 后缀"), pitch, { pitch = it }, L.s("如 C4"))
        }

        Spacer(Modifier.height(4.dp))
        RunBar(
            running = running,
            runLabel = L.s("生成 oto.ini"),
            enabled = wavDir.isNotBlank() && presamp.isNotBlank(),
            onRun = {
                vm.runJob(
                    "oto",
                    JSONObject().apply {
                        put("wav_dir", wavDir.trim())
                        put("presamp", presamp.trim())
                        put("mode", mode)
                        put("cv_params", cvParams)
                        put("vc_params", vcParams)
                        put("cutoff_from_end", otoSpec == 2)
                        put("extend_initial_cutoff", initialJoin == 1)
                        put("initial_offset_prefetch",
                            if (initialJoin == 2) (initialPrefetch.toDoubleOrNull() ?: 0.0) else 0.0)
                        put("write_presamp", writePresamp)
                        put("vv_params", vvParams)
                        put("cv_repeat", cvRepeat.toIntOrNull() ?: 1)
                        put("vc_repeat", vcRepeat.toIntOrNull() ?: 1)
                        put("ignore", ignore)
                        put("template", template.trim())
                        put("encoding", encoding)
                        put("cover", cover)
                        put("oto_style", if (otoSpec == 1) "utau" else "ou")
                        put("pitch", pitch)
                    },
                    L.s("生成 oto.ini")
                )
            },
            onCancel = vm::cancelJob
        )
        Spacer(Modifier.height(70.dp))
    }
}
