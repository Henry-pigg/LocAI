import { Constants } from '../common/Constants';
import { RuntimeSnapshot, DiagnosticsService, ModelUsageRow } from '../service/DiagnosticsService';
import { DownloadStat } from '../service/ModelDownloadService';

function emptySnapshot(): RuntimeSnapshot {
  return {
    appVersion: '', versionCode: 0, bundleName: '',
    engineVersion: '', engineReady: false, demoMode: false, loading: false, generating: false,
    engineUptimeSec: 0, backend: '', appliedConfig: '', backendFallback: '',
    threads: 0, precision: '', memoryMode: '', power: '', contextLength: 0, maxTokens: 0, sampler: '',
    modelName: '', modelFamily: '', modelParamSize: '', modelQuantization: '', modelDiskMB: 0,
    modelLoaded: false, loadCount: 0, lastLoadMs: 0,
    totalGenerations: 0, totalDecodeTokens: 0, totalPrefillMs: 0,
    lastDecodeTokens: 0, lastPrefillMs: 0, lastDecodeSpeed: 0, lastPeakMemoryMB: 0,
    lastDurationMs: 0, peakMemoryMB: 0, avgDecodeSpeed: 0, speedHistory: [],
    pssMB: 0,
    deviceBrand: '', deviceModel: '', osFullName: '', sdkApiVersion: 0, abiList: '',
    screenWidth: 0, screenHeight: 0, screenDensity: 0,
    modelCount: 0, modelsDirMB: 0, models: [],
    downloadActive: false, downloadName: '', downloadSource: '', downloadBytes: 0,
    downloadTotal: 0, downloadStage: '', lastDownload: undefined
  };
}

/**
 * 开发者监控看板：面向 GitHub 分发场景，直接暴露引擎、推理、内存、存储与下载的真实工程数据。
 * 每秒刷新一次，不做平滑、不做估算；系统接口拿不到的值显示「—」。
 */
@Component
export struct DeveloperDashboardView {
  onBack?: () => void;
  @StorageProp('statusBarPx') statusBarPx: number = 0;
  @State s: RuntimeSnapshot = emptySnapshot();
  @State refreshedAt: number = 0;
  private timerId: number = -1;

  aboutToAppear(): void {
    this.refresh();
    this.timerId = setInterval(() => {
      this.refresh();
    }, 1000);
  }

  aboutToDisappear(): void {
    if (this.timerId !== -1) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private async refresh(): Promise<void> {
    try {
      this.s = await DiagnosticsService.getInstance().collect();
      this.refreshedAt = Date.now();
    } catch (err) {
      // 单次采样失败不打断看板，下一轮继续
    }
  }

  // ------------------------------------------------------------------
  // 格式化
  // ------------------------------------------------------------------
  private num(v: number, digits: number): string {
    if (v === 0) {
      return '0';
    }
    return v.toFixed(digits);
  }

  private ms(v: number): string {
    if (v <= 0) {
      return '—';
    }
    if (v >= 1000) {
      return `${(v / 1000).toFixed(2)} s`;
    }
    return `${Math.round(v)} ms`;
  }

  private mb(v: number): string {
    if (v <= 0) {
      return '—';
    }
    return `${v >= 1000 ? (v / 1024).toFixed(2) + ' GB' : v.toFixed(1) + ' MB'}`;
  }

  private bytesMB(v: number): string {
    if (v <= 0) {
      return '—';
    }
    return `${(v / 1048576).toFixed(1)} MB`;
  }

  private uptime(sec: number): string {
    if (sec <= 0) {
      return '—';
    }
    const h: number = Math.floor(sec / 3600);
    const m: number = Math.floor((sec % 3600) / 60);
    const s: number = sec % 60;
    if (h > 0) {
      return `${h}h ${m}m ${s}s`;
    }
    if (m > 0) {
      return `${m}m ${s}s`;
    }
    return `${s}s`;
  }

  private clock(msValue: number): string {
    if (msValue <= 0) {
      return '—';
    }
    const d: Date = new Date(msValue);
    const p = (n: number): string => n < 10 ? `0${n}` : `${n}`;
    return `${p(d.getHours())}:${p(d.getMinutes())}:${p(d.getSeconds())}`;
  }

  private engineStateText(): string {
    if (this.s.loading) {
      return '装载中';
    }
    if (this.s.demoMode) {
      return '示例引擎';
    }
    if (!this.s.engineReady) {
      return '未初始化';
    }
    return this.s.modelLoaded ? '就绪' : '空载';
  }

  private engineStateColor(): ResourceColor {
    if (this.s.loading) {
      return Constants.COLOR_PRIMARY;
    }
    if (this.s.demoMode) {
      return '#B7791F';
    }
    return this.s.engineReady && this.s.modelLoaded ? Constants.COLOR_SUCCESS : Constants.COLOR_TEXT_TERTIARY;
  }

  private configText(): string {
    const raw: string = this.s.appliedConfig;
    if (raw === '') {
      return '—';
    }
    try {
      return raw.replace(/\s+/g, ' ');
    } catch (err) {
      return raw;
    }
  }

  private downloadPercent(): number {
    if (this.s.downloadTotal <= 0) {
      return 0;
    }
    return Math.min(100, Math.round(this.s.downloadBytes / this.s.downloadTotal * 100));
  }

  private peakSpeed(): number {
    if (this.s.speedHistory.length === 0) {
      return 0;
    }
    let max: number = 0;
    for (const v of this.s.speedHistory) {
      max = Math.max(max, v);
    }
    return max;
  }

  // ------------------------------------------------------------------
  // 组件
  // ------------------------------------------------------------------
  @Builder
  Header() {
    Row() {
      Row() {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(22)
          .fontColor([Constants.COLOR_TEXT_PRIMARY])
      }
      .width(44)
      .height(44)
      .justifyContent(FlexAlign.Center)
      .onClick(() => {
        if (this.onBack) {
          this.onBack();
        }
      })

      Column({ space: 2 }) {
        Text('开发者监控')
          .fontSize(22)
          .fontWeight(FontWeight.Bold)
          .fontColor(Constants.COLOR_TEXT_PRIMARY)
        Text('ENGINE TELEMETRY · 1s REFRESH')
          .fontSize(10)
          .letterSpacing(1.2)
          .fontColor(Constants.COLOR_TEXT_TERTIARY)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Row({ space: 6 }) {
        Circle()
          .width(6)
          .height(6)
          .fill(this.s.engineReady ? Constants.COLOR_SUCCESS : Constants.COLOR_TEXT_TERTIARY)
        Text('LIVE')
          .fontSize(10)
          .fontWeight(FontWeight.Medium)
          .letterSpacing(1)
          .fontColor(this.s.engineReady ? Constants.COLOR_SUCCESS : Constants.COLOR_TEXT_TERTIARY)
      }
      .padding({ left: 10, right: 10, top: 6, bottom: 6 })
      .backgroundColor('#FFFFFF')
      .borderRadius(100)
    }
    .width('100%')
    .height(56)
    .padding({ left: 8, right: 16 })
  }

  @Builder
  SectionTitle(title: string) {
    Text(title)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .letterSpacing(0.4)
      .fontColor(Constants.COLOR_TEXT_TERTIARY)
      .width('100%')
      .margin({ left: 4, top: 8 })
  }

  @Builder
  CardHeader(title: string, hint: string) {
    Row() {
      Text(title)
        .fontSize(Constants.FONT_BODY)
        .fontWeight(FontWeight.Medium)
        .fontColor(Constants.COLOR_TEXT_PRIMARY)
      Blank()
      Text(hint)
        .fontSize(10)
        .fontColor(Constants.COLOR_TEXT_TERTIARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .constraintSize({ maxWidth: '48%' })
        .textAlign(TextAlign.End)
    }
    .width('100%')
    .margin({ bottom: 12 })
  }

  @Builder
  KV(label: string, value: string, mono: boolean) {
    Row() {
      Text(label)
        .fontSize(13)
        .fontColor(Constants.COLOR_TEXT_SECONDARY)
      Blank()
      Text(value)
        .fontSize(13)
        .fontColor(Constants.COLOR_TEXT_PRIMARY)
        .fontWeight(FontWeight.Medium)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .textAlign(TextAlign.End)
        .constraintSize({ maxWidth: '64%' })
        .letterSpacing(mono ? 0.2 : 0)
    }
    .width('100%')
    .height(30)
  }

  @Builder
  SplitLine() {
    Divider()
      .strokeWidth(0.5)
      .color('#EFF0F2')
  }

  @Builder
  Kpi(label: string, value: string, unit: string, sub: string, accent: ResourceColor) {
    Column({ space: 3 }) {
      Text(label)
        .fontSize(10)
        .letterSpacing(0.6)
        .fontColor(Constants.COLOR_TEXT_TERTIARY)
      Row({ space: 3 }) {
        Text(value)
          .fontSize(24)
          .fontWeight(FontWeight.Bold)
          .fontColor(accent)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(unit)
          .fontSize(11)
          .fontColor(Constants.COLOR_TEXT_SECONDARY)
          .margin({ top: 8 })
      }
      .alignItems(VerticalAlign.Bottom)
      Text(sub)
        .fontSize(10)
        .fontColor(Constants.COLOR_TEXT_TERTIARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
    }
    .layoutWeight(1)
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .backgroundColor(Color.White)
    .borderRadius(14)
  }

  @Builder
  SpeedChart() {
    Column() {
      this.CardHeader('解码速度历史', 'tok/s · 最近 20 次')

      if (this.s.speedHistory.length === 0) {
        Text('还没有完成的推理。发一条消息后这里会出现每次生成的实际解码速度。')
          .fontSize(12)
          .fontColor(Constants.COLOR_TEXT_TERTIARY)
          .lineHeight(18)
          .width('100%')
      } else {
        Row({ space: 6 }) {
          ForEach(this.s.speedHistory, (v: number, index: number) => {
            Column() {
              Blank()
              Column()
                .width(8)
                .height(Math.max(4, Math.min(52, v / 60 * 52)))
                .backgroundColor(index === this.s.speedHistory.length - 1
                  ? Constants.COLOR_PRIMARY : '#A9C3F5')
                .borderRadius({ topLeft: 3, topRight: 3 })
            }
            .layoutWeight(1)
            .height(56)
            .justifyContent(FlexAlign.End)
          }, (v: number, index: number) => `${index}_${v}`)
        }
        .width('100%')
        .height(56)
        .alignItems(VerticalAlign.Bottom)

        Row() {
          Text(`峰值 ${this.peakSpeed().toFixed(1)} tok/s`)
            .fontSize(10)
            .fontColor(Constants.COLOR_TEXT_TERTIARY)
          Blank()
          Text(`均值 ${this.s.avgDecodeSpeed.toFixed(1)} tok/s`)
            .fontSize(10)
            .fontColor(Constants.COLOR_TEXT_TERTIARY)
        }
        .width('100%')
        .margin({ top: 6 })
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor(Color.White)
    .borderRadius(16)
  }

  @Builder
  DownloadCard() {
    Column() {
      this.CardHeader('下载链路', this.s.downloadActive ? '进行中' : '最近一次')

      if (this.s.downloadActive) {
        Row() {
          Column({ space: 4 }) {
            Text(this.s.downloadName)
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(Constants.COLOR_TEXT_PRIMARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text(`${this.s.downloadSource} · ${this.bytesMB(this.s.downloadBytes)} / ${this.bytesMB(this.s.downloadTotal)}`)
              .fontSize(11)
              .fontColor(Constants.COLOR_TEXT_TERTIARY)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Text(`${this.downloadPercent()}%`)
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(Constants.COLOR_PRIMARY)
        }
        .width('100%')

        Progress({ value: this.downloadPercent(), total: 100, type: ProgressType.Linear })
          .width('100%')
          .height(4)
          .color(Constants.COLOR_PRIMARY)
          .margin({ top: 10, bottom: 8 })

        Text(this.s.downloadStage)
          .fontSize(11)
          .fontColor(Constants.COLOR_TEXT_SECONDARY)
          .maxLines(2)
          .width('100%')
      } else if (this.s.lastDownload !== undefined) {
        // 用类型断言承接，避免在 build 里反复判空
        this.LastDownload(this.s.lastDownload as DownloadStat)
      } else {
        Text('本次启动还没有在线下载记录。')
          .fontSize(12)
          .fontColor(Constants.COLOR_TEXT_TERTIARY)
      }
    }
    .width('100%')
    .padding(16)
    .backgroundColor(Color.White)
    .borderRadius(16)
  }

  @Builder
  LastDownload(stat: DownloadStat) {
    Column() {
      Row() {
        Text(stat.name)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(Constants.COLOR_TEXT_PRIMARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
        Text(stat.ok ? '成功' : '失败')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(stat.ok ? Constants.COLOR_SUCCESS : Constants.COLOR_ERROR)
      }
      .width('100%')

      Text(stat.repo)
        .fontSize(11)
        .fontColor(Constants.COLOR_TEXT_TERTIARY)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .width('100%')
        .margin({ top: 2, bottom: 10 })

      this.KV('文件数', `${stat.files}`, false)
      this.KV('已落盘', this.bytesMB(stat.bytes), true)
      this.KV('耗时', this.ms(stat.durationMs), true)
      this.KV('平均速度', stat.durationMs > 0 ? `${(stat.bytes / 1048576 / (stat.durationMs / 1000)).toFixed(1)} MB/s` : '—', true)
      this.KV('结束时间', this.clock(stat.at), true)
      if (!stat.ok && stat.error !== '') {
        Text(stat.error)
          .fontSize(11)
          .fontColor(Constants.COLOR_ERROR)
          .lineHeight(16)
          .width('100%')
          .margin({ top: 6 })
      }
    }
    .width('100%')
  }

  build() {
    Column() {
      this.Header()

      Scroll() {
        Column({ space: 12 }) {
          // KPI
          Row({ space: 10 }) {
            this.Kpi('引擎运行', `${this.s.engineUptimeSec}`, 's',
              `装载 ${this.s.loadCount} 次`,
              Constants.COLOR_TEXT_PRIMARY)
            this.Kpi('解码速度', this.s.lastDecodeSpeed > 0 ? this.s.lastDecodeSpeed.toFixed(1) : '—', 'tok/s',
              `均值 ${this.s.avgDecodeSpeed > 0 ? this.s.avgDecodeSpeed.toFixed(1) : '—'}`,
              Constants.COLOR_PRIMARY)
          }
          .width('100%')

          Row({ space: 10 }) {
            this.Kpi('首 Token', this.s.lastPrefillMs > 0 ? this.s.lastPrefillMs.toFixed(0) : '—', 'ms',
              `本次 ${this.s.lastDecodeTokens} tok`, Constants.COLOR_TEXT_PRIMARY)
            this.Kpi('累计 Token', `${this.s.totalDecodeTokens}`, 'tok',
              `${this.s.totalGenerations} 次生成`, Constants.COLOR_TEXT_PRIMARY)
          }
          .width('100%')

          this.SectionTitle('ENGINE')

          Column() {
            this.CardHeader('引擎运行时', this.s.engineVersion !== '' ? `MNN ${this.s.engineVersion}` : 'MNN')
            this.KV('状态', this.engineStateText(), false)
            this.SplitLine()
            this.KV('当前模型', this.s.modelName !== '' ? this.s.modelName : '—', false)
            this.SplitLine()
            this.KV('参数 / 量化', `${this.s.modelParamSize !== '' ? this.s.modelParamSize : '—'} · ${this.s.modelQuantization !== '' ? this.s.modelQuantization : '—'}`, true)
            this.SplitLine()
            this.KV('模型装载', this.ms(this.s.lastLoadMs), true)
            this.SplitLine()
            this.KV('装载次数', `${this.s.loadCount}`, true)
            this.SplitLine()
            this.KV('引擎运行时长', this.uptime(this.s.engineUptimeSec), true)
            if (this.s.backendFallback !== '') {
              this.SplitLine()
              Text(this.s.backendFallback)
                .fontSize(11)
                .fontColor('#B7791F')
                .width('100%')
                .margin({ top: 8 })
            }
          }
          .width('100%')
          .padding(16)
          .backgroundColor(Color.White)
          .borderRadius(16)

          Column() {
            this.CardHeader('装载参数', 'Build-time')
            this.KV('后端', this.s.backend.toUpperCase(), true)
            this.SplitLine()
            this.KV('线程', `${this.s.threads}`, true)
            this.SplitLine()
            this.KV('精度', this.s.precision, true)
            this.SplitLine()
            this.KV('内存模式', this.s.memoryMode, true)
            this.SplitLine()
            this.KV('CPU 调度', this.s.power, true)
            this.SplitLine()
            this.KV('上下文 / 上限', `${this.s.contextLength} / ${this.s.maxTokens} tok`, true)
            this.SplitLine()
            this.KV('采样器', this.s.sampler, true)
            this.SplitLine()
            this.KV('实际下发配置', this.configText(), true)
          }
          .width('100%')
          .padding(16)
          .backgroundColor(Color.White)
          .borderRadius(16)

          this.SectionTitle('INFERENCE')

          Column() {
            this.CardHeader('最近一次推理', this.s.lastDurationMs > 0 ? this.ms(this.s.lastDurationMs) : '—')
            this.KV('Prefill 首 Token', this.ms(this.s.lastPrefillMs), true)
            this.SplitLine()
            this.KV('解码 Token', `${this.s.lastDecodeTokens}`, true)
            this.SplitLine()
            this.KV('解码速度', this.s.lastDecodeSpeed > 0 ? `${this.s.lastDecodeSpeed.toFixed(2)} tok/s` : '—', true)
            this.SplitLine()
            this.KV('峰值内存（引擎）', this.s.lastPeakMemoryMB > 0 ? `${this.s.lastPeakMemoryMB.toFixed(0)} MB` : '—', true)
            this.SplitLine()
            this.KV('历史峰值', this.s.peakMemoryMB > 0 ? `${this.s.peakMemoryMB.toFixed(0)} MB` : '—', true)
            this.SplitLine()
            this.KV('累计 Prefill', this.s.totalPrefillMs > 0 ? `${(this.s.totalPrefillMs / 1000).toFixed(1)} s` : '—', true)
            this.SplitLine()
            this.KV('当前状态', this.s.generating ? '生成中' : '空闲', false)
          }
          .width('100%')
          .padding(16)
          .backgroundColor(Color.White)
          .borderRadius(16)

          this.SpeedChart()

          this.SectionTitle('DEVICE & STORAGE')

          Column() {
            this.CardHeader('设备', this.s.abiList)
            this.KV('机型', `${this.s.deviceBrand} ${this.s.deviceModel}`, false)
            this.SplitLine()
            this.KV('系统', this.s.osFullName, false)
            this.SplitLine()
            this.KV('SDK / ABI', `API ${this.s.sdkApiVersion} · ${this.s.abiList}`, true)
            this.SplitLine()
            this.KV('屏幕', `${this.s.screenWidth} × ${this.s.screenHeight} px @ ${this.s.screenDensity}x`, true)
          }
          .width('100%')
          .padding(16)
          .backgroundColor(Color.White)
          .borderRadius(16)

          Column() {
            this.CardHeader('存储', `${this.s.modelCount} 个模型`)
            this.KV('模型占用', this.s.modelsDirMB > 0 ? this.mb(this.s.modelsDirMB) : '0 MB', true)
            this.SplitLine()
            this.KV('模型数量', `${this.s.modelCount}`, true)
            if (this.s.models.length > 0) {
              Divider()
                .strokeWidth(0.5)
                .color('#EFF0F2')
                .margin({ top: 8, bottom: 8 })
              ForEach(this.s.models, (m: ModelUsageRow) => {
                Row({ space: 8 }) {
                  Circle()
                    .width(5)
                    .height(5)
                    .fill(m.active ? Constants.COLOR_SUCCESS : '#D8DCE3')
                  Text(m.name)
                    .fontSize(12)
                    .fontColor(m.active ? Constants.COLOR_TEXT_PRIMARY : Constants.COLOR_TEXT_SECONDARY)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .layoutWeight(1)
                  Text(`${m.paramSize} · ${m.source}`)
                    .fontSize(10)
                    .fontColor(Constants.COLOR_TEXT_TERTIARY)
                  Text(this.mb(m.sizeMB))
                    .fontSize(11)
                    .fontColor(Constants.COLOR_TEXT_SECONDARY)
                    .width(70)
                    .textAlign(TextAlign.End)
                }
                .width('100%')
                .height(28)
              }, (m: ModelUsageRow) => m.name)
            }
          }
          .width('100%')
          .padding(16)
          .backgroundColor(Color.White)
          .borderRadius(16)

          this.DownloadCard()

          this.SectionTitle('BUILD')

          Column() {
            this.CardHeader('构建信息', this.s.bundleName)
            this.KV('版本', this.s.appVersion !== '' ? this.s.appVersion : '—', true)
            this.SplitLine()
            this.KV('versionCode', `${this.s.versionCode}`, true)
            this.SplitLine()
            this.KV('引擎版本', this.s.engineVersion !== '' ? this.s.engineVersion : '—', true)
            this.SplitLine()
            this.KV('采样时间', this.clock(this.refreshedAt), true)
          }
          .width('100%')
          .padding(16)
          .backgroundColor(Color.White)
          .borderRadius(16)

          Text('数据每秒采样一次，全部来自当前进程与系统接口；卸载或重启应用后计数归零。')
            .fontSize(10)
            .fontColor(Constants.COLOR_TEXT_TERTIARY)
            .lineHeight(15)
            .width('100%')
            .padding({ left: 4, right: 4, top: 2, bottom: 20 })
        }
        .width('100%')
        .padding({ left: 16, right: 16, top: 4 })
      }
      .layoutWeight(1)
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(Constants.COLOR_PAGE_BG)
    .padding({ top: px2vp(this.statusBarPx) })
  }
}
