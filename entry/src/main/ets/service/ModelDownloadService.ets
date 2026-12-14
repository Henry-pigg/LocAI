import { fileIo as fs } from '@kit.CoreFileKit';
import { zlib } from '@kit.BasicServicesKit';
import { http } from '@kit.NetworkKit';
import { common } from '@kit.AbilityKit';
import { Logger } from '../common/Logger';
import {
  IGNORED_FILE_NAMES,
  MNN_CORE_FILES,
  ModelRepoRef,
  ModelSource,
  OnlineModelSpec,
  buildModelFileUrl,
  buildRepoListUrl,
  parseRepoInput,
  sourceLabel,
  specToRepoRef
} from '../model/OnlineModels';

/**
 * 模型仓库：登记清单、在线拉取、本地 zip 导入、删除。
 *
 * 在线拉取不再依赖系统下载器，而是用 http 流式下载自己写盘：这样能带 UA、
 * 能拿到真实状态码、能按仓库文件清单校验大小，出问题也能说清楚是哪一步。
 */

/** 历史清单里可能残留 hfmirror/huggingface/local，保留取值以便兼容读取 */
export type DownloadSource = 'modelscope' | 'hfmirror' | 'huggingface' | 'local';

export interface DownloadedModelRecord {
  id: string;
  name: string;
  family: string;
  paramSize: string;
  quantization: string;
  dir: string;
  sizeMB: number;
  repo: string;
  source: DownloadSource;
  createdAt: number;
  /** 旧版本随包内置的演示模型：只用于兼容读取老清单，新版本不会产生 */
  isPreset?: boolean;
}

/** 仓库里的一个文件 */
interface RepoFileEntry {
  /** 相对仓库根的文件路径 */
  path: string;
  /** 字节数，0 表示清单没给（HF 部分仓库） */
  sizeBytes: number;
}

/** 一次下载计划：来源、文件名、总大小 */
interface RepoPlan {
  ref: ModelRepoRef;
  /** 选中的子目录前缀（老仓库把模型放在子目录里时使用），根目录为空串 */
  prefix: string;
  files: RepoFileEntry[];
  totalBytes: number;
}

/** 在线拉取结果：失败时 error 里是能直接展示给用户的原因 */
export interface DownloadOutcome {
  record: DownloadedModelRecord | null;
  error: string;
}

/** 一次在线下载的工程统计，供开发者看板展示 */
export interface DownloadStat {
  name: string;
  repo: string;
  source: DownloadSource;
  /** 已落盘字节数 */
  bytes: number;
  /** 计划文件数 */
  files: number;
  /** 耗时（ms） */
  durationMs: number;
  ok: boolean;
  error: string;
  at: number;
}

interface ModelscopeFile {
  Path?: string;
  Size?: number;
  Type?: string;
}

interface ModelscopeData {
  Files?: ModelscopeFile[];
}

interface ModelscopeResp {
  Code?: number;
  Message?: string;
  Data?: ModelscopeData;
}

interface HfSibling {
  rfilename?: string;
  size?: number;
}

interface HfResp {
  siblings?: HfSibling[];
}

const BYTES_PER_MB: number = 1048576;
const USER_AGENT: string = 'LocAI/1.2 (HarmonyOS; MNN)';
const MAX_FILE_ATTEMPTS: number = 3;

export class ModelDownloadService {
  private static instance: ModelDownloadService;
  private baseDir: string = '';
  private initialized: boolean = false;
  /** 最近一次失败原因，给上层直接展示 */
  private lastError: string = '';

  // ------------------------------------------------------------------
  // 下载运行时指标（看板读取）
  // ------------------------------------------------------------------
  public activeDownloadName: string = '';
  public activeDownloadRepo: string = '';
  public activeDownloadSource: DownloadSource = 'modelscope';
  public activeDownloadBytes: number = 0;
  public activeDownloadTotal: number = 0;
  public activeDownloadStage: string = '';
  /** 最近一次结束（成功或失败）的下载统计 */
  public lastDownload: DownloadStat | undefined = undefined;

  public static getInstance(): ModelDownloadService {
    if (!ModelDownloadService.instance) {
      ModelDownloadService.instance = new ModelDownloadService();
    }
    return ModelDownloadService.instance;
  }

  /** 绑定应用沙箱目录，必须在 UI 侧先调用一次 */
  public initialize(context: common.UIAbilityContext): void {
    if (this.initialized) {
      return;
    }
    this.baseDir = `${context.filesDir}/models`;
    try {
      if (!fs.accessSync(this.baseDir)) {
        fs.mkdirSync(this.baseDir);
      }
      // 旧版本随包内置的 Pocket 0.3B 已下线：升级时连目录带清单一起清掉
      this.purgeLegacyPreset();
      this.initialized = true;
      Logger.info(`Local model store ready: ${this.baseDir}`);
    } catch (err) {
      Logger.error(`Init model store failed: ${JSON.stringify(err)}`);
    }
  }

  // ------------------------------------------------------------------
  // 在线拉取：内置目录
  // ------------------------------------------------------------------

  /**
   * 拉取一个内置在线模型。
   *
   * @param spec       在线模型目录里的条目
   * @param onProgress 进度回调：(已下载字节, 总字节)
   * @param onStage    阶段文案回调，例如「读取仓库文件清单…」
   */
  public async downloadOnlineModel(context: common.UIAbilityContext, spec: OnlineModelSpec,
    onProgress: (receivedBytes: number, totalBytes: number) => void,
    onStage?: (text: string) => void): Promise<DownloadOutcome> {
    if (!this.baseDir) {
      this.initialize(context);
    }
    const ref: ModelRepoRef = specToRepoRef(spec);
    const plan: RepoPlan | null = await this.resolveRepoPlan(ref, onStage);
    if (plan === null) {
      return { record: null, error: this.lastError };
    }
    return await this.downloadPlan(context, plan, spec.id, spec.name, spec.family, spec.paramSize,
      spec.quantization, spec.repo, onProgress, onStage);
  }

  /**
   * 用户粘贴仓库链接直接下载：支持魔搭 / HuggingFace / hf-mirror。
   *
   * 默认按仓库真实文件清单下载（自动识别根目录或子目录里的 MNN 模型），
   * 所以 MNN 新导出（5 件套）和老导出（tokenizer.txt + embeddings）都能拉。
   */
  public async downloadCustomModel(context: common.UIAbilityContext, input: string,
    onProgress: (receivedBytes: number, totalBytes: number) => void,
    onStage?: (text: string) => void): Promise<DownloadOutcome> {
    if (!this.baseDir) {
      this.initialize(context);
    }
    const ref: ModelRepoRef | null = parseRepoInput(input);
    if (ref === null) {
      return {
        record: null,
        error: '链接无法识别，请粘贴完整仓库地址，例如 https://modelscope.cn/models/MNN/Qwen3-4B-MNN'
      };
    }
    const plan: RepoPlan | null = await this.resolveRepoPlan(ref, onStage);
    if (plan === null) {
      return { record: null, error: this.lastError };
    }

    const parts: string[] = ref.repo.split('/');
    const repoName: string = parts.length > 1 ? parts[parts.length - 1] : ref.repo;
    const id: string = `custom-${this.sanitize(ref.repo)}`;
    const family: string = `自定义 · ${sourceLabel(ref.source)}`;
    return await this.downloadPlan(context, plan, id, repoName, family, '自定义', '仓库原样',
      ref.repo, onProgress, onStage);
  }

  // ------------------------------------------------------------------
  // 仓库解析：拉文件清单 → 选出真正的模型目录
  // ------------------------------------------------------------------

  private async resolveRepoPlan(ref: ModelRepoRef, onStage?: (text: string) => void): Promise<RepoPlan | null> {
    this.lastError = '';
    if (onStage) {
      onStage('读取仓库文件清单…');
    }
    let body: string = '';
    try {
      body = await this.httpGetText(buildRepoListUrl(ref.source, ref.repo));
    } catch (err) {
      const msg: string = this.errText(err);
      this.lastError = `连不上 ${sourceLabel(ref.source)}（${msg}）。如果是私有仓库，本应用不支持登录下载。`;
      Logger.error(`list repo failed ${ref.repo}: ${msg}`);
      return null;
    }

    const all: RepoFileEntry[] = this.parseFileList(ref.source, body);
    if (all.length === 0) {
      this.lastError = '仓库不存在、为空，或需要登录（私有仓库无法下载）';
      return null;
    }

    // 优先根目录；根目录没有权重时，找含 llm.mnn.weight 的子目录
    let prefix: string = '';
    let hasRootWeight: boolean = false;
    const dirs: string[] = [];
    for (const f of all) {
      if (f.path === 'llm.mnn.weight') {
        hasRootWeight = true;
      }
      if (f.path.endsWith('/llm.mnn.weight')) {
        const dir: string = f.path.substring(0, f.path.length - '/llm.mnn.weight'.length);
        if (!dirs.includes(dir)) {
          dirs.push(dir);
        }
      }
    }
    if (!hasRootWeight) {
      if (dirs.length === 0) {
        this.lastError = '这个仓库不是 MNN 模型仓库：没找到 llm.mnn.weight';
        return null;
      }
      dirs.sort((a: string, b: string) => a.length - b.length);
      prefix = `${dirs[0]}/`;
    }

    let picked: RepoFileEntry[] = [];
    for (const f of all) {
      if (prefix !== '' && !f.path.startsWith(prefix)) {
        continue;
      }
      if (prefix === '' && f.path.includes('/')) {
        continue;
      }
      const relative: string = prefix === '' ? f.path : f.path.substring(prefix.length);
      if (!this.isWantedFile(relative)) {
        continue;
      }
      picked.push({ path: relative, sizeBytes: f.sizeBytes });
    }

    // 新导出把 embedding 合进 llm.mnn.weight，embeddings_bf16.bin 只是冗余副本：
    // 有 tokenizer.mtok 时跳过它，能省掉一半体积；老导出没有 mtok 时才需要它。
    if (picked.some((f: RepoFileEntry) => f.path === 'tokenizer.mtok')) {
      picked = picked.filter((f: RepoFileEntry) => f.path !== 'embeddings_bf16.bin');
    }

    let totalBytes: number = 0;
    for (const f of picked) {
      totalBytes += f.sizeBytes;
    }

    for (const core of MNN_CORE_FILES) {
      if (!picked.some((f: RepoFileEntry) => f.path === core)) {
        this.lastError = `仓库缺少关键文件 ${core}，不是可装载的 MNN 模型`;
        return null;
      }
    }
    if (picked.length === 0) {
      this.lastError = '仓库里没有可下载的模型文件';
      return null;
    }

    Logger.info(`Repo plan ${ref.repo}: prefix="${prefix}" files=${picked.length} total=${totalBytes}`);
    return { ref: ref, prefix: prefix, files: picked, totalBytes: totalBytes };
  }

  private parseFileList(source: ModelSource, body: string): RepoFileEntry[] {
    const result: RepoFileEntry[] = [];
    try {
      if (source === 'modelscope') {
        const resp: ModelscopeResp = JSON.parse(body) as ModelscopeResp;
        const data: ModelscopeData | undefined = resp.Data;
        const files: ModelscopeFile[] | undefined = data === undefined ? undefined : data.Files;
        if (files === undefined) {
          return result;
        }
        for (const f of files) {
          const path: string = f.Path === undefined ? '' : f.Path;
          if (path === '') {
            continue;
          }
          const size: number = f.Size === undefined ? 0 : f.Size;
          result.push({ path: path, sizeBytes: size });
        }
        return result;
      }
      const resp: HfResp = JSON.parse(body) as HfResp;
      const siblings: HfSibling[] | undefined = resp.siblings;
      if (siblings === undefined) {
        return result;
      }
      for (const s of siblings) {
        const path: string = s.rfilename === undefined ? '' : s.rfilename;
        if (path === '') {
          continue;
        }
        const size: number = s.size === undefined ? 0 : s.size;
        result.push({ path: path, sizeBytes: size });
      }
    } catch (err) {
      Logger.error(`parse file list failed: ${this.errText(err)}`);
    }
    return result;
  }

  private isWantedFile(relative: string): boolean {
    const lower: string = relative.toLowerCase();
    if (lower.endsWith('.md') || false) {
      return false;
    }
    const slash: number = lower.lastIndexOf('/');
    const base: string = slash >= 0 ? lower.substring(slash + 1) : lower;
    if (IGNORED_FILE_NAMES.includes(base)) {
      return false;
    }
    if (base.startsWith('.')) {
      return false;
    }
    // 只保留模型本体与配置，避开仓库里的示例图片/脚本
    if (lower.endsWith('.png') || lower.endsWith('.jpg') || lower.endsWith('.jpeg') ||
      lower.endsWith('.gif') || lower.endsWith('.py') || lower.endsWith('.ipynb') ||
      lower.endsWith('.sh') || lower.endsWith('.h') || lower.endsWith('.cpp')) {
      return false;
    }
    return true;
  }

  // ------------------------------------------------------------------
  // 下载执行：逐文件流式写盘，校验大小，失败重试
  // ------------------------------------------------------------------

  private async downloadPlan(context: common.UIAbilityContext, plan: RepoPlan, id: string, name: string,
    family: string, paramSize: string, quantization: string, repo: string,
    onProgress: (receivedBytes: number, totalBytes: number) => void,
    onStage?: (text: string) => void): Promise<DownloadOutcome> {
    const totalBytes: number = plan.totalBytes;
    const startedAt: number = Date.now();
    const tmpDir: string = `${this.baseDir}/.online_${id}`;
    this.activeDownloadName = name;
    this.activeDownloadRepo = repo;
    this.activeDownloadSource = plan.ref.source;
    this.activeDownloadBytes = 0;
    this.activeDownloadTotal = totalBytes;
    this.activeDownloadStage = '准备下载…';
    const report = (received: number, total: number): void => {
      this.activeDownloadBytes = received;
      this.activeDownloadTotal = total;
      onProgress(received, total);
    };
    const stage = (text: string): void => {
      this.activeDownloadStage = text;
      if (onStage) {
        onStage(text);
      }
    };
    this.removeDirRecursive(tmpDir);
    try {
      fs.mkdirSync(tmpDir);
    } catch (err) {
      Logger.error(`create temp dir failed: ${this.errText(err)}`);
      this.recordDownloadStat(name, repo, plan.ref.source, 0, plan.files.length, startedAt, false,
        '创建下载目录失败，检查手机存储空间');
      return { record: null, error: '创建下载目录失败，检查手机存储空间' };
    }

    let finishedBytes: number = 0;
    for (let i = 0; i < plan.files.length; i++) {
      const entry: RepoFileEntry = plan.files[i];
      stage(`下载 ${entry.path}（${i + 1}/${plan.files.length}）`);
      const url: string = buildModelFileUrl(plan.ref.source, plan.ref.repo, entry.path);
      const dest: string = `${tmpDir}/${entry.path}`;
      const baseBytes: number = finishedBytes;
      try {
        await this.downloadFile(url, dest, entry.sizeBytes, (received: number) => {
          report(baseBytes + received, totalBytes);
        });
      } catch (err) {
        const msg: string = this.errText(err);
        Logger.error(`online download aborted at ${entry.path} (${repo}): ${msg}`);
        this.removeDirRecursive(tmpDir);
        this.recordDownloadStat(name, repo, plan.ref.source, finishedBytes, plan.files.length, startedAt,
          false, `下载 ${entry.path} 失败：${msg}`);
        return { record: null, error: `下载 ${entry.path} 失败：${msg}` };
      }
      finishedBytes += this.fileSize(dest);
      report(finishedBytes, totalBytes);
    }

    const destDir: string = `${this.baseDir}/${id}`;
    try {
      if (fs.accessSync(destDir)) {
        this.removeDirRecursive(destDir);
      }
      fs.renameSync(tmpDir, destDir);
    } catch (err) {
      Logger.error(`move downloaded model failed: ${this.errText(err)}`);
      this.removeDirRecursive(tmpDir);
      this.recordDownloadStat(name, repo, plan.ref.source, finishedBytes, plan.files.length, startedAt,
        false, '下载完成但落盘失败，检查手机存储空间');
      return { record: null, error: '下载完成但落盘失败，检查手机存储空间' };
    }

    const sizeMB: number = Math.round(this.dirSizeBytes(destDir) / BYTES_PER_MB * 10) / 10;
    const record: DownloadedModelRecord = {
      id: id,
      name: name,
      family: family,
      paramSize: paramSize,
      quantization: quantization,
      dir: destDir,
      sizeMB: sizeMB,
      repo: repo,
      source: plan.ref.source,
      createdAt: Date.now()
    };
    this.upsertRecord(record);
    this.recordDownloadStat(name, repo, plan.ref.source, finishedBytes, plan.files.length, startedAt,
      true, '');
    Logger.info(`Online model ready: ${record.name} -> ${destDir} (${sizeMB} MB)`);
    return { record: record, error: '' };
  }

  /** 结束一次下载：清空实时进度并留下工程统计 */
  private recordDownloadStat(name: string, repo: string, source: DownloadSource, bytes: number, files: number,
    startedAt: number, ok: boolean, error: string): void {
    this.activeDownloadName = '';
    this.activeDownloadStage = '';
    this.lastDownload = {
      name: name,
      repo: repo,
      source: source,
      bytes: bytes,
      files: files,
      durationMs: Math.max(0, Date.now() - startedAt),
      ok: ok,
      error: error,
      at: Date.now()
    };
  }

  /** 单文件下载：最多重试 3 次，最终按清单大小校验 */
  private async downloadFile(url: string, dest: string, expectedBytes: number,
    onBytes: (received: number) => void): Promise<void> {
    let lastMsg: string = '';
    for (let attempt = 1; attempt <= MAX_FILE_ATTEMPTS; attempt++) {
      try {
        const actual: number = await this.streamToFile(url, dest, onBytes);
        if (actual <= 0) {
          throw new Error('服务器返回空文件');
        }
        if (expectedBytes > 0 && actual !== expectedBytes) {
          throw new Error(`文件不完整（${actual}/${expectedBytes} 字节）`);
        }
        return;
      } catch (err) {
        lastMsg = this.errText(err);
        Logger.warn(`download attempt ${attempt} failed: ${url} -> ${lastMsg}`);
        if (attempt < MAX_FILE_ATTEMPTS) {
          onBytes(0);
          await this.sleep(1200 * attempt);
        }
      }
    }
    throw new Error(lastMsg === '' ? '未知网络错误' : lastMsg);
  }

  /** http 流式下载到文件，返回实际写入字节数 */
  private streamToFile(url: string, dest: string, onBytes: (received: number) => void): Promise<number> {
    return new Promise<number>((resolve: (value: number) => void, reject: (err: Error) => void) => {
      const req: http.HttpRequest = http.createHttp();
      let file: fs.File | undefined = undefined;
      let received: number = 0;
      let responseCode: number = 0;
      let settled: boolean = false;

      const cleanup = (): void => {
        try {
          if (file !== undefined) {
            fs.closeSync(file.fd);
          }
        } catch (e) {
          Logger.warn('close download fd failed');
        }
        file = undefined;
        try {
          req.destroy();
        } catch (e) {
          Logger.warn('destroy http request failed');
        }
      };
      const fail = (msg: string): void => {
        if (settled) {
          return;
        }
        settled = true;
        cleanup();
        reject(new Error(msg));
      };
      const finish = (): void => {
        if (settled) {
          return;
        }
        settled = true;
        cleanup();
        resolve(received);
      };

      try {
        file = fs.openSync(dest, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      } catch (err) {
        reject(new Error(`创建文件失败：${this.errText(err)}`));
        return;
      }

      req.on('dataReceive', (chunk: ArrayBuffer) => {
        if (settled) {
          return;
        }
        try {
          if (file === undefined) {
            fail('文件句柄未打开');
            return;
          }
          fs.writeSync(file.fd, chunk);
          received += chunk.byteLength;
          onBytes(received);
        } catch (err) {
          fail(`写入失败：${this.errText(err)}`);
        }
      });
      req.on('dataEnd', () => {
        if (responseCode >= 400) {
          fail(`HTTP ${responseCode}`);
        } else {
          finish();
        }
      });

      req.requestInStream(url, {
        method: http.RequestMethod.GET,
        header: { 'User-Agent': USER_AGENT, 'Accept': '*/*', 'Accept-Encoding': 'identity' },
        connectTimeout: 15000,
        readTimeout: 0,
        expectDataType: http.HttpDataType.ARRAY_BUFFER
      }).then((code: number) => {
        responseCode = code;
        if (code >= 400) {
          fail(`HTTP ${code}`);
        }
      }).catch((err: BusinessError) => {
        fail(`网络异常：${err.code} ${err.message}`);
      });
    });
  }

  /** JSON/文本请求 */
  private async httpGetText(url: string): Promise<string> {
    const req: http.HttpRequest = http.createHttp();
    try {
      const resp: http.HttpResponse = await req.request(url, {
        method: http.RequestMethod.GET,
        header: { 'User-Agent': USER_AGENT, 'Accept': 'application/json,text/plain,*/*' },
        connectTimeout: 15000,
        readTimeout: 30000,
        expectDataType: http.HttpDataType.STRING
      });
      if (resp.responseCode >= 400) {
        throw new Error(`HTTP ${resp.responseCode}`);
      }
      const body: string | Object | ArrayBuffer = resp.result;
      if (typeof body !== 'string') {
        throw new Error('返回内容格式异常');
      }
      return body as string;
    } finally {
      try {
        req.destroy();
      } catch (e) {
        Logger.warn('destroy http request failed');
      }
    }
  }

  // ------------------------------------------------------------------
  // 本地清单与工具方法
  // ------------------------------------------------------------------

  /** 该模型是否已经在本地（清单里存在同 id 记录） */
  public hasModel(id: string): boolean {
    return this.loadManifest().some((r: DownloadedModelRecord) => r.id === id);
  }

  public getModelsDir(): string {
    return this.baseDir;
  }

  /** 把 picker 选中的 zip 解到模型目录，成功则登记到 manifest 并返回记录 */
  public async importLocalModel(context: common.UIAbilityContext, zipUri: string,
    displayName?: string): Promise<DownloadedModelRecord | null> {
    try {
      if (!this.baseDir) {
        this.initialize(context);
      }
      const stamp: number = Date.now();
      const cacheZip: string = `${context.cacheDir}/local_import_${stamp}.zip`;
      const src: fs.File = fs.openSync(zipUri, fs.OpenMode.READ_ONLY);
      fs.copyFileSync(src.fd, cacheZip);
      fs.closeSync(src);

      const tmpDir: string = `${this.baseDir}/.import_tmp_${stamp}`;
      if (fs.accessSync(tmpDir)) {
        fs.rmdirSync(tmpDir);
      }
      fs.mkdirSync(tmpDir);
      await zlib.decompressFile(cacheZip, tmpDir);
      try {
        fs.unlinkSync(cacheZip);
      } catch (e) {
        Logger.warn('remove temp zip failed');
      }

      // zip 里可能多套一层目录，找到真正含 config.json 的那一层
      const modelRoot: string = this.findModelRoot(tmpDir, 0);
      if (modelRoot === '') {
        Logger.error(`import failed: no config.json under ${tmpDir}`);
        fs.rmdirSync(tmpDir);
        return null;
      }

      const baseName: string = displayName !== undefined && displayName !== ''
        ? displayName : this.dirBaseName(modelRoot);
      const id: string = this.makeModelId(baseName, stamp);
      const dest: string = `${this.baseDir}/${id}`;
      if (fs.accessSync(dest)) {
        fs.rmdirSync(dest);
      }
      fs.renameSync(modelRoot, dest);
      // 收尾：清掉可能残留的空壳临时目录
      try {
        if (fs.accessSync(tmpDir)) {
          fs.rmdirSync(tmpDir);
        }
      } catch (e) {
        Logger.warn('cleanup tmp dir failed');
      }

      const sizeMB: number = Math.round(this.dirSizeBytes(dest) / BYTES_PER_MB * 10) / 10;
      const record: DownloadedModelRecord = {
        id: id,
        name: baseName,
        family: '本地导入',
        paramSize: '未知',
        quantization: 'INT4',
        dir: dest,
        sizeMB: sizeMB,
        repo: 'local',
        source: 'local',
        createdAt: stamp
      };
      this.upsertRecord(record);
      Logger.info(`Local model imported: ${record.name} -> ${dest} (${sizeMB} MB)`);
      return record;
    } catch (err) {
      Logger.error(`importLocalModel failed: ${JSON.stringify(err)}`);
      return null;
    }
  }

  private findModelRoot(dir: string, depth: number): string {
    if (depth > 3) {
      return '';
    }
    try {
      if (fs.accessSync(`${dir}/config.json`)) {
        return dir;
      }
      const names: string[] = fs.listFileSync(dir);
      for (const name of names) {
        const child: string = `${dir}/${name}`;
        if (name.toLowerCase().endsWith('.json') || name.toLowerCase().endsWith('.mtok') ||
          name.toLowerCase().endsWith('.weight') || name.toLowerCase().endsWith('.mnn')) {
          continue;
        }
        try {
          if (fs.statSync(child).isDirectory()) {
            const found: string = this.findModelRoot(child, depth + 1);
            if (found !== '') {
              return found;
            }
          }
        } catch (e) {
          continue;
        }
      }
    } catch (err) {
      Logger.warn(`scan dir failed: ${dir}`);
    }
    return '';
  }

  private removeDirRecursive(dir: string): void {
    try {
      if (!fs.accessSync(dir)) {
        return;
      }
      const names: string[] = fs.listFileSync(dir);
      for (const name of names) {
        const child: string = `${dir}/${name}`;
        const st = fs.statSync(child);
        if (st.isDirectory()) {
          this.removeDirRecursive(child);
        } else {
          fs.unlinkSync(child);
        }
      }
      fs.rmdirSync(dir);
    } catch (e) {
      Logger.warn(`remove dir failed: ${dir}`);
    }
  }

  private dirBaseName(path: string): string {
    const parts: string[] = path.split('/');
    const last: string = parts.length > 0 ? parts[parts.length - 1] : 'LocalModel';
    return last === '' ? 'LocalModel' : last;
  }

  private sanitize(text: string): string {
    return text.replace(/[^\w.-]/g, '_').toLowerCase();
  }

  private makeModelId(name: string, stamp: number): string {
    const cleaned: string = this.sanitize(name);
    const suffix: string = `${stamp}`.slice(-6);
    return `${cleaned === '' ? 'model' : cleaned}-${suffix}`;
  }

  private fileSize(path: string): number {
    try {
      return fs.statSync(path).size;
    } catch (e) {
      return 0;
    }
  }

  private dirSizeBytes(dir: string): number {
    let total: number = 0;
    try {
      const names: string[] = fs.listFileSync(dir);
      for (const name of names) {
        const child: string = `${dir}/${name}`;
        try {
          const st = fs.statSync(child);
          if (st.isDirectory()) {
            total += this.dirSizeBytes(child);
          } else {
            total += st.size;
          }
        } catch (e) {
          continue;
        }
      }
    } catch (err) {
      Logger.warn(`size calc failed: ${dir}`);
    }
    return total;
  }

  private upsertRecord(record: DownloadedModelRecord): void {
    const records: DownloadedModelRecord[] = this.loadManifest();
    const next: DownloadedModelRecord[] = [];
    for (const r of records) {
      if (r.id !== record.id) {
        next.push(r);
      }
    }
    next.push(record);
    this.writeManifest(next);
  }

  private sleep(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => {
      setTimeout(() => {
        resolve();
      }, ms);
    });
  }

  private errText(err: Object): string {
    const e = err as Error;
    if (e !== undefined && e.message !== undefined && e.message !== '') {
      return e.message;
    }
    return JSON.stringify(err);
  }

  // ------------------------------------------------------------------
  // 模型清单持久化
  // ------------------------------------------------------------------

  private manifestPath(): string {
    return `${this.baseDir}/manifest.json`;
  }

  public loadManifest(): DownloadedModelRecord[] {
    const path: string = this.manifestPath();
    try {
      if (!this.baseDir || !fs.accessSync(path)) {
        return [];
      }
      const text: string = fs.readTextSync(path).trim();
      if (text.length === 0) {
        return [];
      }
      return JSON.parse(text) as DownloadedModelRecord[];
    } catch (err) {
      Logger.warn(`Read manifest failed: ${JSON.stringify(err)}`);
      return [];
    }
  }

  private writeManifest(records: DownloadedModelRecord[]): void {
    try {
      const file: fs.File = fs.openSync(this.manifestPath(),
        fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
      fs.writeSync(file.fd, JSON.stringify(records));
      fs.closeSync(file.fd);
    } catch (err) {
      Logger.error(`Write manifest failed: ${JSON.stringify(err)}`);
    }
  }

  /** 删除旧版内置演示模型：这些记录只可能来自旧安装包，新版本不再生成 */
  private purgeLegacyPreset(): void {
    const records: DownloadedModelRecord[] = this.loadManifest();
    let dirty: boolean = false;
    const keep: DownloadedModelRecord[] = [];
    for (let i = 0; i < records.length; i++) {
      const r: DownloadedModelRecord = records[i];
      if (r.isPreset === true) {
        try {
          if (r.dir !== '' && fs.accessSync(r.dir)) {
            this.removeDirRecursive(r.dir);
          }
        } catch (err) {
          Logger.warn(`Remove legacy preset failed: ${JSON.stringify(err)}`);
        }
        dirty = true;
      } else {
        keep.push(r);
      }
    }
    if (dirty) {
      this.writeManifest(keep);
      Logger.info('Legacy preset model purged');
    }
  }

  /** 删除本地模型：先删目录，再从清单里移除 */
  public deleteModel(record: DownloadedModelRecord): boolean {
    let removed: boolean = true;
    try {
      if (record.dir !== '' && fs.accessSync(record.dir)) {
        this.removeDirRecursive(record.dir);
      }
    } catch (err) {
      removed = false;
      Logger.error(`Remove model dir failed: ${JSON.stringify(err)}`);
    }
    const next: DownloadedModelRecord[] = [];
    for (const r of this.loadManifest()) {
      if (r.id !== record.id) {
        next.push(r);
      }
    }
    this.writeManifest(next);
    return removed;
  }
}
