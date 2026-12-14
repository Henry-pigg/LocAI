# LocAI

**基于阿里巴巴 MNN 推理引擎的 HarmonyOS 端侧离线 AI 对话应用。**

LocAI 把大模型完整跑在手机本地：装载模型后全程离线推理，对话内容不出设备。这个仓库是 **LocAI 社区版（GitHub 分发版）**，与华为应用市场版本的区别是：应用市场版为了过审不联网、模型只能本地导入；社区版恢复了**在线拉取模型**，打开应用即可从魔搭 ModelScope 直接拉一个 MNN 模型下来对话。

- 包名：`com.henry.local`
- 版本：`1.4.0`（versionCode 1000005）
- 目标 SDK：HarmonyOS API 26，向下兼容 HarmonyOS 6.0.0（API 20）
- 安装包：[Releases v1.4.0](https://github.com/Henry-pigg/LocAI/releases/tag/v1.4.0) → `LocAI-1.4.0-signed.hap`（约 7.7 MB，不含模型；模型按需拉取）

---

## 功能

- **在线模型库**：内置 12 个可直接装载的 MNN 模型（0.36B 到 8B），带实时进度、速度与体积；也可以**粘贴魔搭 / HuggingFace / hf-mirror 的仓库链接**，应用会读取仓库文件清单后逐文件下载（不依赖系统下载器，失败自动重试）。
- **本地导入**：自己用 `llmexport.py` 导出 MNN 模型目录，打成 zip 后从文件选择器导入（解压、识别 `config.json`、登记清单）。
- **端侧推理**：C++ NAPI 封装 `MNN::Transformer::Llm`，流式 Token 经线程安全函数回传 ArkUI，首 Token / 解码速率 / 峰值内存实时可见。
- **开发者监控看板**：对话页标题栏波形图标进入，1 秒刷新，展示引擎装载耗时、实际下发配置、推理遥测、设备与 ABI、模型占用、下载链路等真实工程数据（详见下节）。
- **对话体验**：Markdown 与代码高亮、公式排版、深度思考（CoT）折叠卡片、会话历史、复制与重新生成。
- **附件与思考开关**：输入框左下角支持选择文本类附件（`.txt/.md/.json/.csv/.log/.py/.ets` 等，单文件最多 6 000 字），正文随问题一起送进模型；右侧「深度思考」胶囊可随时开关，关闭时 Qwen3 系列会追加 `/no_think` 关闭推理并隐藏思考卡片。
- **模型级参数**：每个模型独立保存 temperature / top-p / 上下文长度 / 线程数 / 量化精度 / 系统提示词。
- **隐私**：首启隐私政策同意页、设置页政策入口；`INTERNET` 权限只用于在线拉取模型，对话内容不出设备。

## 在线模型库

| 模型 | 参数量 | 大小 | 说明 |
| --- | --- | --- | --- |
| Qwen3-0.6B | 0.6B | 402 MB | 推荐，中文对话与指令跟随最稳 |
| Qwen2.5-0.5B-Instruct | 0.5B | 257 MB | 最轻量中文，下载与装载最快 |
| SmolLM2-360M-Instruct | 0.36B | 198 MB | 体积最小，英文为主 |
| TinyLlama-1.1B-Chat | 1.1B | 528 MB | 英文对话，中文辅助 |
| Llama-3.2-1B-Instruct | 1B | 632 MB | 英文理解与写作强于 TinyLlama |
| Qwen2.5-1.5B-Instruct | 1.5B | 791 MB | 能力与速度均衡，建议 8 GB 内存 |
| Qwen2.5-Coder-1.5B-Instruct | 1.5B | 837 MB | 专攻代码补全与报错解释 |
| SmolLM2-1.7B-Instruct | 1.7B | 871 MB | 英文综合能力同档最强 |
| Qwen3-1.7B | 1.7B | 1080 MB | 长回答质量好，装载较慢 |
| Qwen3-4B-Instruct-2507 | 4B | 2354 MB | 手机端最强中文档位，建议 12 GB 内存 |
| Qwen2.5-7B-Instruct | 7B | 3592 MB | 接近桌面端体验，需预留 5 GB 空间 |
| Qwen3-8B | 8B | 3845 MB | 目录天花板，建议 16 GB 内存 |

内置目录的下载地址拼装规则（魔搭公开仓库，无需登录）：

```
https://modelscope.cn/api/v1/models/{owner}/{repo}/repo?Revision=master&FilePath={file}
```

**自定义仓库**：在「在线模型库」顶部粘贴仓库链接即可，支持三种来源，自动识别域名：

```
https://modelscope.cn/models/owner/name
https://huggingface.co/owner/name
https://hf-mirror.com/owner/name
owner/name            # 不带域名时默认按魔搭解析
```

应用会先读仓库文件清单（魔搭 `repo/files` 接口、HF `api/models?blobs=true`），自动选中根目录或含 `llm.mnn.weight` 的子目录，下载其中全部模型文件（文档、示例图、脚本会被跳过）；有 `tokenizer.mtok` 的新导出会跳过冗余的 `embeddings_bf16.bin`，省掉一半体积。每个文件按清单大小校验，失败自动重试 3 次。

下载完成后落到应用私有目录 `files/models/<id>/` 并登记到 `files/models/manifest.json`。

## 开发者监控看板

面向 GitHub 开发者分发场景，对话页标题栏的波形图标进入「开发者监控」浮层。页面每秒采样一次，所有数值来自当前进程计数或系统接口，不做平滑和估算；系统接口拿不到的字段显示 `—`。

| 分组 | 指标 | 来源 / 含义 |
| --- | --- | --- |
| 概览 | 引擎运行时长、装载次数 | `MnnChatService.engineStartedAt / loadCount` |
| 概览 | 解码速度、均值 | 最近一次与最近 20 次的 `decodeSpeedTokensPerSec` |
| 概览 | 首 Token、累计 Token | `prefillLatencyMs`、本次/累计 `decodeTokens` |
| 引擎 | 状态、MNN 版本 | 引擎初始化、装载中、示例引擎、空载；`getEngineVersion()` |
| 引擎 | 当前模型、参数/量化、模型装载耗时、装载次数、运行时长 | `MnnChatService` 进程内计数，装载耗时含原生 `loadModel` 全流程 |
| 装载参数 | 后端、线程、精度、内存模式、CPU 调度、上下文/上限、采样器 | 当前 `InferenceConfig` |
| 装载参数 | 实际下发配置 | 原生 `getAppliedConfig()`，GPU 回落 CPU 后以这里为准 |
| 推理 | Prefill、解码 Token、解码速度、引擎峰值内存、历史峰值、累计 Prefill | 原生每次生成结束回传的 stats JSON |
| 推理 | 解码速度历史 | 最近 20 次生成的柱状趋势 |
| 设备 | 机型、系统、SDK/ABI、屏幕分辨率与 DPI | `deviceInfo` + `display` |
| 存储 | 模型数量、模型总占用、逐个模型的参数量/来源/体积 | `manifest.json`，当前装载模型带绿点 |
| 下载 | 进行中任务的文件阶段、已下载/总量、百分比 | 下载服务实时字段 |
| 下载 | 最近一次任务的文件数、落盘字节、耗时、平均速度、失败原因 | 成功或失败都会留档 |
| 构建 | versionName / versionCode / bundleName / 采样时间 | `bundleManager` |

看板计数只存在于当前进程：应用重启或覆盖安装后归零，历史峰值也随之重置。

## 安装（侧载）

> 鸿蒙应用没有 Android 那种“任意 apk 装了就完事”的自由度：官方明确「暂不支持侧载（直接安装包体）」，安装必须带合法签名。下面两条路都能用，按你的情况选。

**方式一：直接装已签名包（推荐先试）**

1. 在 [Releases v1.4.0](https://github.com/Henry-pigg/LocAI/releases/tag/v1.4.0) 下载 `LocAI-1.4.0-signed.hap`，用 `SHA256SUMS.txt` 核对校验值；也可以直接用仓库 `dist/` 里的同名文件；
2. 手机开启「开发者模式」与「USB 调试」，用数据线连电脑、允许调试授权；把 HAP 传到手机后在文件管理里点开安装，或电脑装好 DevEco Studio（自带 `hdc`）执行：

```powershell
hdc list targets
hdc install -r LocAI-1.4.0-signed.hap
hdc shell aa start -a EntryAbility -b com.henry.local
```

v1.4.0 的 signed 包用作者调试证书签名（Profile 已写入作者的设备 UDID），**只对作者本人已注册的设备有效**；其他设备请下载 `LocAI-1.4.0-unsigned.hap`，按方式二用你自己的调试证书签名后安装。

**方式二：自己签名（最稳）**

1. 用 DevEco Studio 打开本仓库工程；
2. `File → Project Structure → Signing Configs` 勾选 **Automatically generate signature**，登录你的华为开发者账号（需实名）；
3. 连接手机，点 **Run 'entry'**，DevEco 会用你的调试证书重签并直接装上。

调试签名会写入你设备的 UDID，**只对你自己注册过的设备有效**，不要把它当成可分发的安装包。仓库里的 `dist/LocAI-1.4.0-unsigned.hap` 供你自己签名使用。

## 从源码构建

环境：DevEco Studio 6.0（自带 API 26 SDK）、Node 与 hvigor 随 IDE 提供、`arm64-v8a` 真机。

```powershell
# 命令行编译（Windows，pwsh）
$env:PATH = "D:\Apps\DevEco Studio\tools\node;D:\Apps\DevEco Studio\tools\hvigor\bin;D:\Apps\DevEco Studio\jbr\bin;D:\Apps\DevEco Studio\sdk\default\openharmony\toolchains;" + $env:PATH
$env:DEVECO_SDK_HOME = "D:\Apps\DevEco Studio\sdk"
hvigorw --mode module -p product=default -p module=entry@default assembleHap --no-daemon
```

产物在 `entry/build/default/outputs/default/`。仓库不含 `.cert/`（`.gitignore` 已排除 p12 / cer / p7b），`build-profile.json5` 的签名配置指向 `.cert/locai.p12`，所以**在你自己的机器上要么补上证书，要么改成你的签名配置**；只编译不装可用 `-BuildOnly`：

```powershell
pwsh -File scripts\build-and-install.ps1 -BuildOnly
```

## 工程结构

```
locai_github/
├── AppScope/                         # 应用级配置与图标
├── entry/src/main/
│   ├── cpp/                          # MNN 桥接层（NAPI、流式缓冲、引擎包装）
│   ├── ets/
│   │   ├── entryability/EntryAbility.ets   # 窗口沉浸、首启同意页、自动装载
│   │   ├── common/                         # 设计令牌、日志、沉浸工具
│   │   ├── model/
│   │   │   ├── OnlineModels.ets            # 在线模型目录（仓库、文件、体积）
│   │   │   ├── ModelConfig.ets             # 模型展示实体
│   │   │   └── InferenceParams.ets
│   │   ├── service/
│   │   │   ├── ModelDownloadService.ets    # 在线拉取 / 本地导入 / 清单 / 删除
│   │   │   ├── MnnChatService.ets          # 推理调度与流式解析
│   │   │   ├── DiagnosticsService.ets      # 看板采样：引擎/内存/设备/存储
│   │   │   └── SessionService.ets          # 会话持久化
│   │   ├── components/                     # 气泡、输入栏、Markdown、CoT、监控看板等
│   │   └── pages/
│   │       ├── ChatPage.ets                # 对话主界面
│   │       ├── ModelManagerPage.ets        # 模型管理（含在线模型库入口）
│   │       ├── OnlineModelPage.ets         # 在线模型库浮层
│   │       └── SettingsPage.ets            # 推理参数与应用信息
│   └── resources/                          # 字符串、颜色、图标
├── scripts/build-and-install.ps1     # 一键编译 / 装机
└── dist/                             # 已打包的 HAP 与校验值
```

## 权限与隐私

- 仅申请 `ohos.permission.INTERNET`，用途是**在线拉取模型**；对话、会话记录、参数配置全部留在应用沙箱，不上传任何内容。
- 模型下载结束后可断网使用；卸载应用时系统会一并清除模型与对话记录。
- 回复正文不附加「内容由 AI 生成」标记，复制到的也只是正文本身；内容可能存在误差，不构成专业意见。

## 已知限制

- 仅打包 `arm64-v8a`（MNN 原生库如此），**x86_64 模拟器装不上**，请用真机。
- 1.5B / 1.7B 模型首轮装载峰值内存较高，内存小于 8 GB 的设备建议先用 0.5B / 0.6B。
- 在线拉取支持魔搭 / HuggingFace / hf-mirror 的**公开**仓库；私有仓库需要登录，社区版不支持。
- 发布证书签名包在部分机型会被系统策略拦下，这是鸿蒙分发机制决定的，此时请自行用调试证书签名。

## 许可

- 本仓库代码：Apache License 2.0（见 `LICENSE`）。
- 推理引擎：阿里巴巴 [MNN](https://github.com/alibaba/MNN)，Apache License 2.0。
- 模型权重版权归各模型原作者，下载即表示你同意对应仓库的许可条款（魔搭 `MNN` 组织仓库均为公开模型）。

## 更新日志

**1.4.0（2026-12-13）**

- 输入框新增附件按钮：可选多个文本类附件，界面只显示文件名与体积，正文按 `【附件：文件名】` 拼进 prompt；单文件截断到 6 000 字，最多 3 个。
- 新增「深度思考」开关：开启走模型默认推理；关闭时对 Qwen3 系列追加 `/no_think`，并隐藏思考卡片。开关状态跨会话记忆。
- CoT 解析重构：以累计原文实时切分，支持 `<think>`、`thinking`、`reasoning`、`thought` 等标签，标签跨 token 也能识别；思考过程生成完自动折叠，可手动展开、可复制。
- 用户消息气泡展示附件清单；会话持久化同步保存附件与思考开关状态。

**1.3.0（2026-12-13）**

- 新增开发者监控看板：每秒采样，覆盖引擎装载与配置、推理遥测、内存、设备/ABI、模型占用与下载链路，失败原因也会留档。
- 设置页删除「AI 内容标识」分组（显式标识、隐式标识、复制与分享三张卡片）。
- 去掉回复下方的「内容由 AI 生成」文案、输入框下方常驻提示，以及复制时追加的「（内容由 AI 生成）」前缀；复制内容只保留正文。
- 引擎侧新增装载耗时、装载次数、累计 Token/Prefill、历史峰值内存等进程内计数，供看板读取。

**1.2.0（2026-12-13）**

- 修复在线拉取「网络异常」：不再走系统下载器，改为应用内 http 流式下载，带 UA、真实状态码与逐文件大小校验，失败自动重试 3 次。
- 在线模型从 5 个扩到 12 个（新增 SmolLM2-360M / 1.7B、Llama-3.2-1B、Qwen2.5-Coder-1.5B、Qwen3-4B-2507、Qwen2.5-7B、Qwen3-8B）。
- 新增自定义仓库：粘贴魔搭 / HuggingFace / hf-mirror 链接即可下载，自动识别模型子目录，兼容新旧两种 MNN 导出格式。
- 有 tokenizer.mtok 的新导出自动跳过冗余 embeddings，下载体积减半。

**1.1.0（2026-11-25）**

- 恢复在线拉取模型：新增在线模型库页面，五款 MNN 模型带进度下载，落盘即登记。
- 社区版不再内置 0.3B 演示模型，安装包从 175 MB 降到 7.5 MB，模型按需下载。
- 重新申请 `INTERNET` 权限，仅用于模型下载。
- 打包签名改为 AGC 发布证书（`com.henry.local`），并提供未签名包供自行签名。
