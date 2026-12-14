import { Constants } from '../common/Constants';
import { ONLINE_MODELS, OnlineModelSpec, parseRepoInput, sourceLabel } from '../model/OnlineModels';
import { DownloadedModelRecord, ModelDownloadService } from '../service/ModelDownloadService';
import { Immersive } from '../common/Immersive';
import { common } from '@kit.AbilityKit';
import promptAction from '@ohos.promptAction';

/**
 * 在线模型库：内置魔搭 MNN 目录 + 自定义仓库直链下载。
 *
 * 自定义仓库支持魔搭 ModelScope / HuggingFace / hf-mirror：粘贴链接后自动
 * 读仓库文件清单，按真实文件逐个下载并校验大小，不再依赖系统下载器。
 */
@Component
export struct OnlineModelView {
  @StorageProp('statusBarPx') statusBarPx: number = 0;
  /** 正在拉取的模型 id；'custom' 表示自定义仓库任务 */
  @State downloadingId: string = '';
  /** 当前任务百分比 0-100 */
  @State percent: number = 0;
  /** 已下载 / 总大小文案 */
  @State sizeText: string = '';
  /** 实时速度文案 */
  @State speedText: string = '';
  /** 当前阶段文案（读取清单 / 第几个文件） */
  @State stageText: string = '';
  /** 已在本地的模型 id 列表 */
  @State finishedIds: string[] = [];
  /** 自定义仓库输入框 */
  @State repoInput: string = '';
  /** 自定义仓库最近一次失败原因 */
  @State customError: string = '';
  private lastBytes: number = 0;
  private lastAt: number = 0;
  onBack?: () => void;
  onModelReady?: (record: DownloadedModelRecord) => void;

  aboutToAppear(): void {
    this.refreshFinished();
  }

  private refreshFinished(): void {
    const ids: string[] = [];
    for (const record of ModelDownloadService.getInstance().loadManifest()) {
      ids.push(record.id);
    }
    this.finishedIds = ids;
  }

  private titleHeight(): number {
    return 64 + px2vp(this.statusBarPx);
  }

  private isFinished(id: string): boolean {
    return this.finishedIds.includes(id);
  }

  private repoHint(): string {
    const ref = parseRepoInput(this.repoInput);
    if (ref === null) {
      return '自动识别来源 · 不带域名时按魔搭处理';
    }
    return `${sourceLabel(ref.source)} · ${ref.repo}`;
  }

  private onBytes(received: number, total: number): void {
    const pct: number = total <= 0 ? 0 : Math.min(100, Math.round(received / total * 100));
    this.percent = pct;
    if (total > 0) {
      this.sizeText = `${(received / 1048576).toFixed(1)} / ${(total / 1048576).toFixed(1)} MB`;
    } else {
      this.sizeText = `${(received / 1048576).toFixed(1)} MB`;
    }
    const now: number = Date.now();
    if (now - this.lastAt >= 800) {
      const delta: number = received - this.lastBytes;
      const seconds: number = (now - this.lastAt) / 1000;
      this.speedText = `下载中 · ${(delta / 1048576 / seconds).toFixed(1)} MB/s`;
      this.lastBytes = received;
      this.lastAt = now;
    }
  }

  private resetProgress(initialSizeText: string): void {
    this.percent = 0;
    this.sizeText = initialSizeText;
    this.speedText = '准备中…';
    this.stageText = '读取仓库文件清单…';
    this.lastBytes = 0;
    this.lastAt = Date.now();
  }

  private async startDownload(item: OnlineModelSpec): Promise<void> {
    if (this.downloadingId !== '') {
      promptAction.showToast({ message: '已有模型正在拉取，等它完成再试' });
      return;
    }
    this.downloadingId = item.id;
    this.customError = '';
    this.resetProgress(`0 / ${item.sizeMB} MB`);

    const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    const outcome = await ModelDownloadService.getInstance().downloadOnlineModel(context, item,
      (received: number, total: number) => {
        this.onBytes(received, total);
      },
      (stage: string) => {
        this.stageText = stage;
      });

    this.downloadingId = '';
    this.stageText = '';
    this.speedText = '';
    this.percent = 0;
    if (outcome.record === null) {
      promptAction.showToast({ message: `拉取失败：${outcome.error}` });
      return;
    }
    this.refreshFinished();
    promptAction.showToast({ message: `${outcome.record.name} 已下载（${outcome.record.sizeMB} MB），返回后可装载` });
    if (this.onModelReady) {
      this.onModelReady(outcome.record);
    }
  }

  private async startCustom(): Promise<void> {
    if (this.downloadingId !== '') {
      promptAction.showToast({ message: '已有模型正在拉取，等它完成再试' });
      return;
    }
    const input: string = this.repoInput.trim();
    if (input === '') {
      promptAction.showToast({ message: '先粘贴一个仓库链接，例如 modelscope.cn/models/MNN/Qwen3-4B-MNN' });
      return;
    }
    this.downloadingId = 'custom';
    this.customError = '';
    this.resetProgress('0 MB');

    const context: common.UIAbilityContext = getContext(this) as common.UIAbilityContext;
    const outcome = await ModelDownloadService.getInstance().downloadCustomModel(context, input,
      (received: number, total: number) => {
        this.onBytes(received, total);
      },
      (stage: string) => {
        this.stageText = stage;
      });

    this.downloadingId = '';
    this.stageText = '';
    this.speedText = '';
    this.percent = 0;
    if (outcome.record === null) {
      this.customError = outcome.error;
      promptAction.showToast({ message: '自定义仓库下载失败，原因见输入框下方' });
      return;
    }
    this.repoInput = '';
    this.refreshFinished();
    promptAction.showToast({ message: `${outcome.record.name} 已下载（${outcome.record.sizeMB} MB），返回后可装载` });
    if (this.onModelReady) {
      this.onModelReady(outcome.record);
    }
  }

  @Builder
  HeaderBar() {
    Row({ space: 8 }) {
      if (Immersive.isSupported()) {
        Button({ type: ButtonType.Circle, stateEffect: true, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(20)
            .fontColor([Constants.COLOR_TEXT_PRIMARY])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width(40)
        .height(40)
        .padding(0)
        .backgroundColor(Color.Transparent)
        .systemMaterial(Immersive.titleMaterial())
        .onClick(() => {
          if (this.onBack) {
            this.onBack();
          }
        })
      } else {
        Button({ type: ButtonType.Circle, stateEffect: true, buttonStyle: ButtonStyleMode.TEXTUAL }) {
          SymbolGlyph($r('sys.symbol.chevron_left'))
            .fontSize(20)
            .fontColor([Constants.COLOR_TEXT_PRIMARY])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width(40)
        .height(40)
        .padding(0)
        .backgroundColor(Color.Transparent)
        .onClick(() => {
          if (this.onBack) {
            this.onBack();
          }
        })
      }

      Column({ space: 2 }) {
        Text('在线模型库')
          .fontSize(Constants.FONT_PAGE_TITLE)
          .fontWeight(FontWeight.Bold)
          .fontColor(Constants.COLOR_TEXT_PRIMARY)
        Text('魔搭 / HuggingFace / hf-mirror，下载后可离线对话')
          .fontSize(Constants.FONT_CAPTION)
          .fontColor(Constants.COLOR_TEXT_TERTIARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)
    }
    .width('100%')
    .height('100%')
    .padding({ left: 8, right: 16, top: px2vp(this.statusBarPx) })
    .alignItems(VerticalAlign.Center)
    .linearGradient({ angle: 180, colors: Immersive.TITLE_MASK_GRADIENT })
  }

  @Builder
  ProgressBlock() {
    Column({ space: 6 }) {
      Progress({ value: this.percent, total: 100, type: ProgressType.Linear })
        .width('100%')
        .color(Constants.COLOR_PRIMARY)
        .backgroundColor('#EDEEF0')
      Row() {
        Text(this.sizeText)
          .fontSize(Constants.FONT_BADGE)
          .fontColor(Constants.COLOR_TEXT_TERTIARY)
        Blank()
        Text(this.speedText)
          .fontSize(Constants.FONT_BADGE)
          .fontColor(Constants.COLOR_TEXT_TERTIARY)
      }
      .width('100%')
      if (this.stageText !== '') {
        Text(this.stageText)
          .fontSize(Constants.FONT_BADGE)
          .fontColor(Constants.COLOR_TEXT_TERTIARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
    }
    .width('100%')
    .padding({ left: 16, right: 16, bottom: 16 })
  }

  @Builder
  CustomRepoCard() {
    Column() {
      Row({ space: 8 }) {
        Column({ space: 2 }) {
          Row({ space: 6 }) {
            Text('自定义仓库')
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(Constants.COLOR_TEXT_PRIMARY)
            Text('直链')
              .fontSize(Constants.FONT_BADGE)
              .fontColor(Constants.COLOR_PRIMARY)
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .backgroundColor(Constants.COLOR_PRIMARY_LIGHT)
              .borderRadius(9)
          }
          Text('粘贴魔搭 / HuggingFace / hf-mirror 的仓库链接，自动拉取其中的 MNN 模型')
            .fontSize(Constants.FONT_CAPTION)
            .fontColor(Constants.COLOR_TEXT_TERTIARY)
            .maxLines(2)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 16, bottom: 10 })

      TextInput({ text: this.repoInput, placeholder: 'https://modelscope.cn/models/MNN/Qwen3-4B-MNN' })
        .height(44)
        .width('100%')
        .fontSize(Constants.FONT_BODY)
        .fontColor(Constants.COLOR_TEXT_PRIMARY)
        .placeholderColor(Constants.COLOR_TEXT_TERTIARY)
        .backgroundColor('#F5F6F8')
        .borderRadius(12)
        .padding({ left: 12, right: 12 })
        .margin({ left: 16, right: 16 })
        .enabled(this.downloadingId === '')
        .onChange((value: string) => {
          this.repoInput = value;
          if (this.customError !== '') {
            this.customError = '';
          }
        })

      Row({ space: 8 }) {
        Button('解析并下载')
          .fontSize(Constants.FONT_CAPTION)
          .height(34)
          .padding({ left: 16, right: 16 })
          .backgroundColor(Constants.COLOR_PRIMARY)
          .fontColor(Color.White)
          .fontWeight(FontWeight.Medium)
          .enabled(this.downloadingId === '')
          .opacity(this.downloadingId === '' ? 1 : 0.5)
          .onClick(() => {
            this.startCustom();
          })
        Blank()
        Text(this.repoHint())
          .fontSize(Constants.FONT_BADGE)
          .fontColor(Constants.COLOR_TEXT_TERTIARY)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
          .textAlign(TextAlign.End)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 10, bottom: this.downloadingId === 'custom' || this.customError !== '' ? 6 : 16 })

      if (this.downloadingId === 'custom') {
        this.ProgressBlock()
      }

      if (this.customError !== '') {
        Text(this.customError)
          .fontSize(Constants.FONT_BADGE)
          .fontColor('#D93025')
          .lineHeight(17)
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 14 })
      }
    }
    .width('100%')
    .backgroundColor(Constants.COLOR_CARD_BG)
    .borderRadius(16)
    .clip(true)
  }

  @Builder
  ActionArea(item: OnlineModelSpec) {
    if (this.isFinished(item.id)) {
      Text('已下载')
        .fontSize(Constants.FONT_CAPTION)
        .fontColor(Constants.COLOR_SUCCESS)
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .backgroundColor('#EAF5EC')
        .borderRadius(12)
    } else if (this.downloadingId === item.id) {
      Text(`${this.percent}%`)
        .fontSize(Constants.FONT_CAPTION)
        .fontColor(Constants.COLOR_PRIMARY)
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .backgroundColor(Constants.COLOR_PRIMARY_LIGHT)
        .borderRadius(12)
    } else if (this.downloadingId !== '') {
      Text('等待中')
        .fontSize(Constants.FONT_CAPTION)
        .fontColor(Constants.COLOR_TEXT_TERTIARY)
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .backgroundColor('#F0F2F5')
        .borderRadius(12)
    } else {
      Button('拉取')
        .fontSize(Constants.FONT_CAPTION)
        .height(32)
        .padding({ left: 14, right: 14 })
        .backgroundColor(Constants.COLOR_PRIMARY)
        .fontColor(Color.White)
        .fontWeight(FontWeight.Medium)
        .onClick(() => {
          this.startDownload(item);
        })
    }
  }

  @Builder
  ModelCard(item: OnlineModelSpec) {
    Column() {
      Row({ space: 12 }) {
        Stack() {
          SymbolGlyph($r('sys.symbol.square_stack_3d'))
            .fontSize(22)
            .fontColor(['#5B6472'])
            .renderingStrategy(SymbolRenderingStrategy.SINGLE)
        }
        .width(44)
        .height(44)
        .borderRadius(12)
        .backgroundColor('#F0F2F5')

        Column({ space: 4 }) {
          Row({ space: 6 }) {
            Text(item.name)
              .fontSize(17)
              .fontWeight(FontWeight.Medium)
              .fontColor(Constants.COLOR_TEXT_PRIMARY)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
            Text(item.badge)
              .fontSize(Constants.FONT_BADGE)
              .fontColor(Constants.COLOR_PRIMARY)
              .padding({ left: 7, right: 7, top: 2, bottom: 2 })
              .backgroundColor(Constants.COLOR_PRIMARY_LIGHT)
              .borderRadius(9)
          }
          .width('100%')

          Text(`${item.family} · ${item.paramSize} · ${item.quantization} · ${item.sizeMB} MB`)
            .fontSize(Constants.FONT_CAPTION)
            .fontColor(Constants.COLOR_TEXT_TERTIARY)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .width('100%')
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        this.ActionArea(item)
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 16, bottom: 12 })

      Text(item.summary)
        .fontSize(Constants.FONT_CAPTION)
        .fontColor(Constants.COLOR_TEXT_SECONDARY)
        .lineHeight(19)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 14 })

      if (this.downloadingId === item.id) {
        this.ProgressBlock()
      }
    }
    .width('100%')
    .backgroundColor(Constants.COLOR_CARD_BG)
    .borderRadius(16)
    .clip(true)
  }

  build() {
    Stack({ alignContent: Alignment.Top }) {
      Column() {
        List({ space: 12 }) {
          ListItem() {
            this.CustomRepoCard()
          }
          ListItem() {
            Text(`内置目录来自魔搭 MNN 组织公开仓库；自定义仓库按仓库文件清单逐个下载并校验大小。拉取后推理全程离线。`)
              .fontSize(Constants.FONT_CAPTION)
              .fontColor(Constants.COLOR_TEXT_TERTIARY)
              .lineHeight(19)
              .width('100%')
              .padding({ left: 4, right: 4, top: 4, bottom: 4 })
          }
          ForEach(ONLINE_MODELS, (item: OnlineModelSpec) => {
            ListItem() {
              this.ModelCard(item)
            }
          })
        }
        .layoutWeight(1)
        .width('100%')
        .padding({ left: 16, right: 16, bottom: 24 })
        .scrollBar(BarState.Off)
        .contentStartOffset(this.titleHeight() + 12)
        .clipContent(ContentClipMode.BOUNDARY)
      }
      .width('100%')
      .height('100%')
      .backgroundColor(Constants.COLOR_PAGE_BG)

      Column() {
        this.HeaderBar()
      }
      .width('100%')
      .height(this.titleHeight())
    }
    .width('100%')
    .height('100%')
  }
}
