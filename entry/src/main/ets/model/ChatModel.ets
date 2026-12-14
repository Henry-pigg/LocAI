export type MessageRole = 'user' | 'assistant' | 'system';

export interface InferenceTelemetry {
  prefillLatencyMs: number;
  decodeTokens: number;
  decodeSpeedTokensPerSec: number;
  peakMemoryMB: number;
  totalDurationMs: number;
}

export interface ChatAttachment {
  name: string;
  sizeBytes: number;
  /** 读取时截断后的纯文本，发送时拼进 prompt；界面上只展示文件名 */
  text: string;
}

@Observed
export class ChatMessage {
  id: string = '';
  role: MessageRole = 'user';
  content: string = '';
  thinkingContent: string = '';
  /** 思考开关关闭时不渲染思考卡片，但内容仍保留在会话里 */
  thinkingEnabled: boolean = true;
  attachments: ChatAttachment[] = [];
  isThinkingExpanded: boolean = true;
  isGenerating: boolean = false;
  timestamp: number = 0;
  telemetry?: InferenceTelemetry;

  constructor(role: MessageRole, content: string = '') {
    this.id = 'msg_' + Date.now() + '_' + Math.floor(Math.random() * 1000);
    this.role = role;
    this.content = content;
    this.timestamp = Date.now();
  }
}
