import { ChatAttachment, ChatMessage } from '../model/ChatModel';
import { Constants } from '../common/Constants';
import { ThinkingCard } from './ThinkingCard';
import { MarkdownView } from './MarkdownView';
import { TelemetryBadge } from './TelemetryBadge';
import { WatermarkService } from '../service/WatermarkService';
import promptAction from '@ohos.promptAction';
import pasteboard from '@ohos.pasteboard';

@Component
export struct MessageBubble {
  @ObjectLink message: ChatMessage;
  /** 全局思考开关关掉时，连历史里的思考卡片也不再展开 */
  @Prop showThinking: boolean = true;
  onRegenerate?: () => void;

  private sizeLabel(bytes: number): string {
    if (bytes >= 1024) {
      return `${Math.max(1, Math.round(bytes / 1024))} KB`;
    }
    return `${bytes} B`;
  }

  build() {
    Row() {
      if (this.message.role === 'assistant') {
        // 极简字标头像，避免彩色圆形贴纸感
        Text('M')
          .fontSize(12)
          .fontWeight(FontWeight.Bold)
          .letterSpacing(0.8)
          .fontColor(Constants.COLOR_TEXT_SECONDARY)
          .width(24)
          .height(24)
          .textAlign(TextAlign.Center)
          .backgroundColor('#EDEFF3')
          .borderRadius(8)
          .margin({ right: 10, top: 2 })

        Column() {
          if (this.message.thinkingContent && this.showThinking && this.message.thinkingEnabled) {
            ThinkingCard({
              thinkingText: this.message.thinkingContent,
              isGenerating: this.message.isGenerating
            })
          }

          // 生成中也走 Markdown 渲染：标题/列表/公式即时成形，不再先出原始符号
          MarkdownView({
            rawText: this.message.content,
            isGenerating: this.message.isGenerating
          })

          if (this.message.telemetry && !this.message.isGenerating) {
            TelemetryBadge({ telemetry: this.message.telemetry })
          }

          if (!this.message.isGenerating && this.message.content) {
            Row({ space: 14 }) {
              Text('复制')
                .fontSize(Constants.FONT_BADGE)
                .fontColor(Constants.COLOR_TEXT_TERTIARY)
                .onClick(() => {
                  // 复制时剥掉文末的隐式水印字符，正文原样进剪贴板，不再附加任何标识前缀
                  const plain: string = WatermarkService.getInstance().strip(this.message.content);
                  const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, plain);
                  pasteboard.getSystemPasteboard().setData(data).then(() => {
                    promptAction.showToast({ message: '已复制到剪贴板' });
                  }).catch((err: Error) => {
                    promptAction.showToast({ message: `复制失败：${err.message}` });
                  });
                })

              if (this.onRegenerate) {
                Text('重新生成')
                  .fontSize(Constants.FONT_BADGE)
                  .fontColor(Constants.COLOR_TEXT_TERTIARY)
                  .onClick(() => {
                    if (this.onRegenerate) {
                      this.onRegenerate();
                    }
                  })
              }
            }
            .margin({ top: 10 })
          }
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
        .margin({ right: 12 })

      } else {
        Blank()

        Column({ space: 6 }) {
          Text(this.message.content)
            .fontSize(Constants.FONT_BODY)
            .fontColor(Color.White)
            .lineHeight(25)
            .width('100%')

          if (this.message.attachments.length > 0) {
            Divider()
              .color('#33FFFFFF')
              .strokeWidth(0.5)
              .margin({ top: 2 })

            ForEach(this.message.attachments, (file: ChatAttachment) => {
              Row({ space: 6 }) {
                Text('TXT')
                  .fontSize(9)
                  .fontWeight(FontWeight.Bold)
                  .letterSpacing(0.5)
                  .fontColor('#B3FFFFFF')
                Text(file.name)
                  .fontSize(Constants.FONT_BADGE)
                  .fontColor('#E6FFFFFF')
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
                  .constraintSize({ maxWidth: 168 })
                Text(this.sizeLabel(file.sizeBytes))
                  .fontSize(10)
                  .fontColor('#99FFFFFF')
              }
            }, (file: ChatAttachment) => file.name)
          }
        }
        .alignItems(HorizontalAlign.Start)
        .padding({ left: 14, right: 14, top: 10, bottom: 10 })
        .backgroundColor(Constants.COLOR_USER_BUBBLE)
        .borderRadius({
          topLeft: 18,
          topRight: 6,
          bottomLeft: 18,
          bottomRight: 18
        })
        .constraintSize({ maxWidth: '78%' })
      }
    }
    .width('100%')
    .justifyContent(this.message.role === 'user' ? FlexAlign.End : FlexAlign.Start)
    .alignItems(VerticalAlign.Top)
    .padding({ left: Constants.PAGE_PADDING, right: Constants.PAGE_PADDING, top: 10, bottom: 10 })
  }
}
