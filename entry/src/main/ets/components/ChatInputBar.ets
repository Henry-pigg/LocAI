import { Constants } from '../common/Constants';
import { ChatAttachment } from '../model/ChatModel';

@Component
export struct ChatInputBar {
  @Link inputText: string;
  @Link attachments: ChatAttachment[];
  @Prop isGenerating: boolean = false;
  @Prop thinkingEnabled: boolean = true;
  onSend?: (text: string) => void;
  onStop?: () => void;
  onAttachFile?: () => void;
  onRemoveAttachment?: (index: number) => void;
  onToggleThinking?: () => void;

  private sizeLabel(bytes: number): string {
    if (bytes >= 1024 * 1024) {
      return `${(bytes / 1024 / 1024).toFixed(1)} MB`;
    }
    if (bytes >= 1024) {
      return `${Math.max(1, Math.round(bytes / 1024))} KB`;
    }
    return `${bytes} B`;
  }

  build() {
    Column() {
      Column({ space: 6 }) {
        if (this.attachments.length > 0) {
          Scroll() {
            Row({ space: 6 }) {
              ForEach(this.attachments, (file: ChatAttachment, index: number) => {
                Row({ space: 6 }) {
                  Text('TXT')
                    .fontSize(9)
                    .fontWeight(FontWeight.Bold)
                    .letterSpacing(0.6)
                    .fontColor(Constants.COLOR_TEXT_TERTIARY)
                  Text(file.name)
                    .fontSize(Constants.FONT_BADGE)
                    .fontColor(Constants.COLOR_TEXT_SECONDARY)
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                    .constraintSize({ maxWidth: 132 })
                  Text(this.sizeLabel(file.sizeBytes))
                    .fontSize(10)
                    .fontColor(Constants.COLOR_TEXT_TERTIARY)
                  SymbolGlyph($r('sys.symbol.xmark'))
                    .fontSize(11)
                    .fontColor([Constants.COLOR_TEXT_TERTIARY])
                    .padding(2)
                    .onClick(() => {
                      if (this.onRemoveAttachment) {
                        this.onRemoveAttachment(index);
                      }
                    })
                }
                .height(28)
                .padding({ left: 8, right: 6 })
                .backgroundColor('#F1F3F6')
                .borderRadius(9)
              }, (file: ChatAttachment, index: number) => `${file.name}_${index}`)
            }
            .padding({ left: 4, right: 4 })
          }
          .scrollable(ScrollDirection.Horizontal)
          .scrollBar(BarState.Off)
          .width('100%')
        }

        TextArea({
          text: this.inputText,
          placeholder: this.attachments.length > 0 ? '基于附件提问…' : '问点什么…'
        })
          .width('100%')
          .constraintSize({ minHeight: 44, maxHeight: 112 })
          .backgroundColor(Color.Transparent)
          .borderRadius(0)
          .padding({ left: 6, right: 6, top: 6, bottom: 2 })
          .fontSize(Constants.FONT_BODY)
          .fontColor(Constants.COLOR_TEXT_PRIMARY)
          .placeholderColor(Constants.COLOR_TEXT_TERTIARY)
          .onChange((val: string) => {
            this.inputText = val;
          })

        Row() {
          Row({ space: 8 }) {
            Button({ type: ButtonType.Circle, stateEffect: true }) {
              SymbolGlyph($r('sys.symbol.plus'))
                .fontSize(17)
                .fontColor([Constants.COLOR_TEXT_SECONDARY])
            }
            .width(32)
            .height(32)
            .backgroundColor('#F1F3F6')
            .onClick(() => {
              if (this.onAttachFile) {
                this.onAttachFile();
              }
            })

            Row({ space: 6 }) {
              Circle()
                .width(6)
                .height(6)
                .fill(this.thinkingEnabled ? '#69A6FF' : '#C4C9D2')
              Text('深度思考')
                .fontSize(Constants.FONT_BADGE)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.thinkingEnabled ? Color.White : Constants.COLOR_TEXT_SECONDARY)
            }
            .height(32)
            .padding({ left: 11, right: 12 })
            .backgroundColor(this.thinkingEnabled ? '#15171A' : '#F1F3F6')
            .borderRadius(16)
            .onClick(() => {
              if (this.onToggleThinking) {
                this.onToggleThinking();
              }
            })
          }

          Blank()

          if (this.isGenerating) {
            Button({ type: ButtonType.Circle, stateEffect: true }) {
              Text('■')
                .fontSize(12)
                .fontColor(Color.White)
            }
            .width(38)
            .height(38)
            .backgroundColor(Constants.COLOR_TEXT_PRIMARY)
            .onClick(() => {
              if (this.onStop) {
                this.onStop();
              }
            })
          } else {
            Button({ type: ButtonType.Circle, stateEffect: true }) {
              Text('↑')
                .fontSize(19)
                .fontWeight(FontWeight.Medium)
                .fontColor(Color.White)
            }
            .width(38)
            .height(38)
            .backgroundColor(this.inputText.trim().length > 0 ? Constants.COLOR_PRIMARY : '#C9CFD8')
            .enabled(this.inputText.trim().length > 0)
            .onClick(() => {
              const query = this.inputText.trim();
              if (query.length > 0 && this.onSend) {
                this.onSend(query);
              }
            })
          }
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
      }
      .width('100%')
      .padding({ left: 8, right: 6, top: 8, bottom: 6 })
      .backgroundColor(Constants.COLOR_CARD_BG)
      .borderRadius(22)
      .border({ width: 0.5, color: Constants.COLOR_CARD_BORDER })
      .shadow({ radius: 12, color: '#0D121826', offsetY: 2 })
    }
    .width('100%')
    .padding({ left: 16, right: 16, top: 8, bottom: 8 })
    .backgroundColor(Constants.COLOR_PAGE_BG)
  }
}
