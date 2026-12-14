/**
 * 在线模型目录 + 自定义仓库解析
 *
 * 内置目录只登记「MNN 导出的可直接装载」的模型；自定义仓库支持用户粘贴
 * 魔搭 ModelScope / HuggingFace / hf-mirror 的仓库链接，解析后按仓库实际
 * 文件清单下载（MNN 新旧两种导出格式都能吃下：5 件套或 tokenizer.txt +
 * embeddings_bf16.bin 的旧格式）。
 *
 * 下载源：
 *  - 魔搭   https://modelscope.cn/api/v1/models/{repo}/repo?Revision=master&FilePath={file}
 *  - HF     https://huggingface.co/{repo}/resolve/main/{file}
 *  - 镜像   https://hf-mirror.com/{repo}/resolve/main/{file}
 */

export type ModelSource = 'modelscope' | 'huggingface' | 'hfmirror';

/** 一个仓库的定位信息 */
export interface ModelRepoRef {
  source: ModelSource;
  /** owner/name */
  repo: string;
  /** 网页地址，用于展示与排错 */
  webUrl: string;
}

export interface OnlineModelSpec {
  /** 本地清单 id：同一个 id 只会存一份，重复拉取视为更新 */
  id: string;
  /** 展示名 */
  name: string;
  /** 模型家族 */
  family: string;
  /** 参数量，例如 0.6B */
  paramSize: string;
  /** 量化方式 */
  quantization: string;
  /** 需要下载的总大小（MB，按仓库当前文件大小计算） */
  sizeMB: number;
  /** 仓库全名：owner/name */
  repo: string;
  /** 下载源，缺省按魔搭处理 */
  source?: ModelSource;
  /** 一句话说明，用来帮用户选型 */
  summary: string;
  /** 角标文案，例如「推荐」「轻量」 */
  badge: string;
}

/** 在线清单里的模型文件按仓库真实清单来，不再硬编码 5 件套 */
export const MNN_CORE_FILES: string[] = [
  'config.json',
  'llm.mnn',
  'llm.mnn.weight'
];

/** 文档类文件不下载 */
export const IGNORED_FILE_NAMES: string[] = [
  '.gitattributes',
  '.gitignore',
  '.ds_store',
  'configuration.json',
  'readme.md'
];

export const ONLINE_MODELS: OnlineModelSpec[] = [
  {
    id: 'online-qwen3-0.6b',
    name: 'Qwen3-0.6B',
    family: '通义千问 Qwen3',
    paramSize: '0.6B',
    quantization: 'INT4',
    sizeMB: 402.4,
    repo: 'MNN/Qwen3-0.6B-MNN',
    summary: '最新一代小模型，中文对话与指令跟随明显好于上一代，手机端综合体验最稳。',
    badge: '推荐'
  },
  {
    id: 'online-qwen2.5-0.5b',
    name: 'Qwen2.5-0.5B-Instruct',
    family: '通义千问 Qwen2.5',
    paramSize: '0.5B',
    quantization: 'INT4',
    sizeMB: 256.8,
    repo: 'MNN/Qwen2.5-0.5B-Instruct-MNN',
    summary: '体积最小的中文模型，下载快、装载快，适合先跑通端侧推理。',
    badge: '轻量'
  },
  {
    id: 'online-smollm2-360m',
    name: 'SmolLM2-360M-Instruct',
    family: 'SmolLM2',
    paramSize: '0.36B',
    quantization: 'INT4',
    sizeMB: 198.0,
    repo: 'MNN/SmolLM2-360M-Instruct-MNN',
    summary: '全网最轻的可用对话模型之一，英文为主，适合当随手问答的小助手。',
    badge: '极轻'
  },
  {
    id: 'online-tinyllama-1.1b',
    name: 'TinyLlama-1.1B-Chat',
    family: 'TinyLlama',
    paramSize: '1.1B',
    quantization: 'INT4',
    sizeMB: 528.0,
    repo: 'MNN/TinyLlama-1.1B-Chat-v1.0-MNN',
    summary: '英文对话流畅，中文仅供辅助；想练英文问答可以选它。',
    badge: '英文'
  },
  {
    id: 'online-llama3.2-1b',
    name: 'Llama-3.2-1B-Instruct',
    family: 'Llama 3.2',
    paramSize: '1B',
    quantization: 'INT4',
    sizeMB: 632.2,
    repo: 'MNN/Llama-3.2-1B-Instruct-MNN',
    summary: 'Meta 最新一代小模型，英文理解与写作比 TinyLlama 明显更强。',
    badge: '英文'
  },
  {
    id: 'online-qwen2.5-1.5b',
    name: 'Qwen2.5-1.5B-Instruct',
    family: '通义千问 Qwen2.5',
    paramSize: '1.5B',
    quantization: 'INT4',
    sizeMB: 790.9,
    repo: 'MNN/Qwen2.5-1.5B-Instruct-MNN',
    summary: '能力与速度的平衡点，写代码、做总结都能用；建议 8GB 内存起步。',
    badge: '均衡'
  },
  {
    id: 'online-qwen2.5-coder-1.5b',
    name: 'Qwen2.5-Coder-1.5B-Instruct',
    family: '通义千问 Coder',
    paramSize: '1.5B',
    quantization: 'INT4',
    sizeMB: 836.9,
    repo: 'MNN/Qwen2.5-Coder-1.5B-Instruct-MNN',
    summary: '专攻代码补全与解释，手机端写小脚本、读报错信息比通用模型更准。',
    badge: '代码'
  },
  {
    id: 'online-smollm2-1.7b',
    name: 'SmolLM2-1.7B-Instruct',
    family: 'SmolLM2',
    paramSize: '1.7B',
    quantization: 'INT4',
    sizeMB: 871.1,
    repo: 'MNN/SmolLM2-1.7B-Instruct-MNN',
    summary: '英文综合能力同档最强的小模型之一，回答简洁不啰嗦。',
    badge: '英文'
  },
  {
    id: 'online-qwen3-1.7b',
    name: 'Qwen3-1.7B',
    family: '通义千问 Qwen3',
    paramSize: '1.7B',
    quantization: 'INT4',
    sizeMB: 1080.3,
    repo: 'MNN/Qwen3-1.7B-MNN',
    summary: '这一档里最能打的通用模型，长回答质量高；下载与首轮装载都更慢。',
    badge: '强能力'
  },
  {
    id: 'online-qwen3-4b-2507',
    name: 'Qwen3-4B-Instruct-2507',
    family: '通义千问 Qwen3',
    paramSize: '4B',
    quantization: 'INT4',
    sizeMB: 2353.5,
    repo: 'MNN/Qwen3-4B-Instruct-2507-MNN',
    summary: '手机端能跑的最强中文模型档位，逻辑推理与长文写作明显上台阶；建议 12GB 内存。',
    badge: '旗舰'
  },
  {
    id: 'online-qwen2.5-7b',
    name: 'Qwen2.5-7B-Instruct',
    family: '通义千问 Qwen2.5',
    paramSize: '7B',
    quantization: 'INT4',
    sizeMB: 3592.1,
    repo: 'MNN/Qwen2.5-7B-Instruct-MNN',
    summary: '7B 通用模型，回答质量接近桌面端体验；下载约 3.6GB，需预留 5GB 空间。',
    badge: '大模型'
  },
  {
    id: 'online-qwen3-8b',
    name: 'Qwen3-8B',
    family: '通义千问 Qwen3',
    paramSize: '8B',
    quantization: 'INT4',
    sizeMB: 3844.8,
    repo: 'MNN/Qwen3-8B-MNN',
    summary: '目录里能力天花板，适合 16GB 内存机型；下载与首轮装载都最慢。',
    badge: '超大'
  }
];

/** 按 id 查目录条目，找不到返回 undefined */
export function findOnlineModel(id: string): OnlineModelSpec | undefined {
  for (const item of ONLINE_MODELS) {
    if (item.id === id) {
      return item;
    }
  }
  return undefined;
}

/** 来源展示名 */
export function sourceLabel(source: ModelSource): string {
  if (source === 'hfmirror') {
    return 'HF-Mirror';
  }
  if (source === 'huggingface') {
    return 'HuggingFace';
  }
  return '魔搭 ModelScope';
}

/** 解析用户粘贴的仓库链接；无法识别返回 null */
export function parseRepoInput(raw: string): ModelRepoRef | null {
  let text: string = raw.trim();
  if (text === '') {
    return null;
  }
  // 去掉聊天里一起复制过来的引号/括号/尖括号
  text = text.replace(/^[<"'（(【\s]+/, '').replace(/[>"'）)】\s]+$/, '');
  // 去掉查询参数与锚点
  const q: number = text.indexOf('?');
  if (q >= 0) {
    text = text.substring(0, q);
  }
  const h: number = text.indexOf('#');
  if (h >= 0) {
    text = text.substring(0, h);
  }

  let source: ModelSource = 'modelscope';
  let rest: string = text;

  if (/^https?:\/\//i.test(text)) {
    rest = text.replace(/^https?:\/\//i, '');
    const slash: number = rest.indexOf('/');
    if (slash < 0) {
      return null;
    }
    const host: string = rest.substring(0, slash).toLowerCase();
    rest = rest.substring(slash + 1);
    if (host.indexOf('hf-mirror') >= 0) {
      source = 'hfmirror';
    } else if (host.indexOf('huggingface') >= 0 || host === 'hf.co' || host.endsWith('.hf.co')) {
      source = 'huggingface';
    } else if (host.indexOf('modelscope') >= 0) {
      source = 'modelscope';
    } else {
      return null;
    }
  }

  // 去掉 models/ datasets/ 等前缀；dataset 链接不支持
  if (/^datasets\//i.test(rest)) {
    return null;
  }
  rest = rest.replace(/^models\//i, '');
  // 去掉 /tree/main/... /resolve/main/... 这类尾巴
  const treeIdx: number = rest.indexOf('/tree/');
  const resolveIdx: number = rest.indexOf('/resolve/');
  let cut: number = -1;
  if (treeIdx >= 0) {
    cut = treeIdx;
  }
  if (resolveIdx >= 0 && (cut < 0 || resolveIdx < cut)) {
    cut = resolveIdx;
  }
  if (cut >= 0) {
    rest = rest.substring(0, cut);
  }

  const segs: string[] = rest.split('/').filter((s: string) => s.length > 0);
  if (segs.length < 2) {
    return null;
  }
  let owner: string = segs[0];
  let name: string = segs[1];
  if (name.toLowerCase().endsWith('.git')) {
    name = name.substring(0, name.length - 4);
  }
  try {
    owner = decodeURIComponent(owner);
    name = decodeURIComponent(name);
  } catch (e) {
    return null;
  }
  const ok: RegExp = /^[A-Za-z0-9._-]+$/;
  if (!ok.test(owner) || !ok.test(name)) {
    return null;
  }
  const repo: string = `${owner}/${name}`;
  return { source: source, repo: repo, webUrl: buildRepoWebUrl(source, repo) };
}

export function buildRepoWebUrl(source: ModelSource, repo: string): string {
  if (source === 'hfmirror') {
    return `https://hf-mirror.com/${repo}`;
  }
  if (source === 'huggingface') {
    return `https://huggingface.co/${repo}`;
  }
  return `https://modelscope.cn/models/${repo}`;
}

/** 仓库文件清单接口 */
export function buildRepoListUrl(source: ModelSource, repo: string): string {
  if (source === 'hfmirror') {
    return `https://hf-mirror.com/api/models/${repo}?blobs=true`;
  }
  if (source === 'huggingface') {
    return `https://huggingface.co/api/models/${repo}?blobs=true`;
  }
  return `https://modelscope.cn/api/v1/models/${repo}/repo/files?Revision=master&Recursive=true`;
}

/** 单个文件的下载地址 */
export function buildModelFileUrl(source: ModelSource, repo: string, fileName: string): string {
  const encoded: string = encodeURIComponent(fileName);
  if (source === 'hfmirror') {
    return `https://hf-mirror.com/${repo}/resolve/main/${encoded}`;
  }
  if (source === 'huggingface') {
    return `https://huggingface.co/${repo}/resolve/main/${encoded}`;
  }
  return `https://modelscope.cn/api/v1/models/${repo}/repo?Revision=master&FilePath=${encoded}`;
}

/** 内置目录条目转仓库引用（缺省来源为魔搭） */
export function specToRepoRef(spec: OnlineModelSpec): ModelRepoRef {
  const source: ModelSource = spec.source === undefined ? 'modelscope' : spec.source;
  return { source: source, repo: spec.repo, webUrl: buildRepoWebUrl(source, spec.repo) };
}
