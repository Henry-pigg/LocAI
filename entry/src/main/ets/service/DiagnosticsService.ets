import { deviceInfo } from '@kit.BasicServicesKit';
import { bundleManager } from '@kit.AbilityKit';
import { display } from '@kit.ArkUI';
import { MnnChatService } from './MnnChatService';
import { DownloadStat, DownloadedModelRecord, DownloadSource, ModelDownloadService } from './ModelDownloadService';
import { InferenceTelemetry } from '../model/ChatModel';
import { ModelInfo } from '../model/ModelConfig';

/** 看板里的单条模型占用 */
export interface ModelUsageRow {
  name: string;
  paramSize: string;
  quantization: string;
  sizeMB: number;
  source: string;
  active: boolean;
}

/**
 * 开发者监控快照：所有值都来自进程内真实计数或系统接口，
 * 不做任何美化或估算（拿不到的字段保持 0 / 空串，由 UI 显示 "—"）。
 */
export interface RuntimeSnapshot {
  // 构建
  appVersion: string;
  versionCode: number;
  bundleName: string;

  // 引擎
  engineVersion: string;
  engineReady: boolean;
  demoMode: boolean;
  loading: boolean;
  generating: boolean;
  engineUptimeSec: number;
  backend: string;
  appliedConfig: string;
  backendFallback: string;
  threads: number;
  precision: string;
  memoryMode: string;
  power: string;
  contextLength: number;
  maxTokens: number;
  sampler: string;

  // 模型
  modelName: string;
  modelFamily: string;
  modelParamSize: string;
  modelQuantization: string;
  modelDiskMB: number;
  modelLoaded: boolean;
  loadCount: number;
  lastLoadMs: number;

  // 推理累计
  totalGenerations: number;
  totalDecodeTokens: number;
  totalPrefillMs: number;
  lastDecodeTokens: number;
  lastPrefillMs: number;
  lastDecodeSpeed: number;
  lastPeakMemoryMB: number;
  lastDurationMs: number;
  peakMemoryMB: number;
  avgDecodeSpeed: number;
  speedHistory: number[];

  // 内存
  pssMB: number;

  // 设备
  deviceBrand: string;
  deviceModel: string;
  osFullName: string;
  sdkApiVersion: number;
  abiList: string;
  screenWidth: number;
  screenHeight: number;
  screenDensity: number;

  // 存储 / 模型
  modelCount: number;
  modelsDirMB: number;
  models: ModelUsageRow[];

  // 下载
  downloadActive: boolean;
  downloadName: string;
  downloadSource: string;
  downloadBytes: number;
  downloadTotal: number;
  downloadStage: string;
  lastDownload: DownloadStat | undefined;
}

const BYTES_PER_MB: number = 1048576;

function sourceLabel(source: DownloadSource): string {  if (source === 'modelscope') {
    return 'ModelScope';
  }
  if (source === 'hfmirror') {
    return 'HF-Mirror';
  }
  if (source === 'huggingface') {
    return 'HuggingFace';
  }
  return '本地导入';
}

export class DiagnosticsService {
  private static instance: DiagnosticsService;
  /** 最近 20 次生成的实际解码速度（tok/s） */
  private speedHistory: number[] = [];
  private lastRecordedGenerationAt: number = 0;

  public static getInstance(): DiagnosticsService {
    if (!DiagnosticsService.instance) {
      DiagnosticsService.instance = new DiagnosticsService();
    }
    return DiagnosticsService.instance;
  }

  private recordSpeed(telemetry: InferenceTelemetry | undefined, generationAt: number): void {
    if (telemetry === undefined || generationAt === this.lastRecordedGenerationAt) {
      return;
    }
    this.lastRecordedGenerationAt = generationAt;
    if (telemetry.decodeSpeedTokensPerSec > 0) {
      this.speedHistory.push(Math.round(telemetry.decodeSpeedTokensPerSec * 10) / 10);
      if (this.speedHistory.length > 20) {
        this.speedHistory.shift();
      }
    }
  }

  private averageSpeed(): number {
    if (this.speedHistory.length === 0) {
      return 0;
    }
    let sum: number = 0;
    for (const v of this.speedHistory) {
      sum += v;
    }
    return Math.round(sum / this.speedHistory.length * 10) / 10;
  }

  public async collect(): Promise<RuntimeSnapshot> {
    const engine: MnnChatService = MnnChatService.getInstance();
    const downloads: ModelDownloadService = ModelDownloadService.getInstance();
    const config = engine.getInferenceConfig();
    const model: ModelInfo = engine.getCurrentModel();
    const telemetry: InferenceTelemetry | undefined = engine.lastTelemetry;
    this.recordSpeed(telemetry, engine.lastGenerationAt);

    let appVersion: string = '';
    let versionCode: number = 0;
    let bundleName: string = '';
    try {
      const info = bundleManager.getBundleInfoForSelfSync(
        bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      appVersion = info.versionName;
      versionCode = info.versionCode;
      bundleName = info.name;
    } catch (err) {
      // 拿不到包信息时保持空串，UI 显示占位
    }

    // PSS 需要 hidebug 在后台线程采样，当前版本先用系统接口拿不到就留空
    const pssMB: number = 0;

    let screenWidth: number = 0;
    let screenHeight: number = 0;
    let screenDensity: number = 0;
    try {
      const d = display.getDefaultDisplaySync();
      screenWidth = d.width;
      screenHeight = d.height;
      screenDensity = Math.round(d.densityPixels * 100) / 100;
    } catch (err) {
      // 取不到显示信息时保持 0
    }


    const records: DownloadedModelRecord[] = downloads.loadManifest();
    const models: ModelUsageRow[] = [];
    let modelsDirMB: number = 0;
    let activeRecord: DownloadedModelRecord | undefined = undefined;
    for (const r of records) {
      modelsDirMB += r.sizeMB;
      if (r.id === model.id) {
        activeRecord = r;
      }
      models.push({
        name: r.name,
        paramSize: r.paramSize,
        quantization: r.quantization,
        sizeMB: r.sizeMB,
        source: sourceLabel(r.source),
        active: r.id === model.id
      });
    }

    const activeName: string = downloads.activeDownloadName;
    return {
      appVersion: appVersion,
      versionCode: versionCode,
      bundleName: bundleName,

      engineVersion: engine.getEngineVersion(),
      engineReady: engine.engineStartedAt > 0,
      demoMode: engine.isDemoMode(),
      loading: engine.isLoadingModel(),
      generating: engine.isGeneratingState(),
      engineUptimeSec: engine.engineStartedAt > 0
        ? Math.max(0, Math.round((Date.now() - engine.engineStartedAt) / 1000)) : 0,
      backend: config.backend,
      appliedConfig: engine.getNativeAppliedConfig(),
      backendFallback: engine.lastBackendFallback,
      threads: config.threads,
      precision: config.precision,
      memoryMode: config.memory,
      power: config.power,
      contextLength: config.contextLength,
      maxTokens: config.maxTokens,
      sampler: config.sampler,

      modelName: model.name,
      modelFamily: model.family,
      modelParamSize: model.paramSize,
      modelQuantization: model.quantization,
      modelDiskMB: activeRecord === undefined ? 0 : activeRecord.sizeMB,
      modelLoaded: model.isLoaded,
      loadCount: engine.loadCount,
      lastLoadMs: engine.lastLoadMs,

      totalGenerations: engine.totalGenerations,
      totalDecodeTokens: engine.totalDecodeTokens,
      totalPrefillMs: engine.totalPrefillMs,
      lastDecodeTokens: telemetry === undefined ? 0 : telemetry.decodeTokens,
      lastPrefillMs: telemetry === undefined ? 0 : telemetry.prefillLatencyMs,
      lastDecodeSpeed: telemetry === undefined ? 0 : telemetry.decodeSpeedTokensPerSec,
      lastPeakMemoryMB: telemetry === undefined ? 0 : telemetry.peakMemoryMB,
      lastDurationMs: telemetry === undefined ? 0 : telemetry.totalDurationMs,
      peakMemoryMB: engine.peakMemoryMB,
      avgDecodeSpeed: this.averageSpeed(),
      speedHistory: this.speedHistory.slice(),

      pssMB: pssMB,

      deviceBrand: deviceInfo.brand,
      deviceModel: deviceInfo.marketName !== '' ? `${deviceInfo.marketName} · ${deviceInfo.productModelAlias}` : deviceInfo.productModel,
      osFullName: deviceInfo.osFullName,
      sdkApiVersion: deviceInfo.sdkApiVersion,
      abiList: deviceInfo.abiList,
      screenWidth: screenWidth,
      screenHeight: screenHeight,
      screenDensity: screenDensity,

      modelCount: records.length,
      modelsDirMB: Math.round(modelsDirMB * 10) / 10,
      models: models,

      downloadActive: activeName !== '',
      downloadName: activeName,
      downloadSource: activeName !== '' ? sourceLabel(downloads.activeDownloadSource) : '',
      downloadBytes: downloads.activeDownloadBytes,
      downloadTotal: downloads.activeDownloadTotal,
      downloadStage: downloads.activeDownloadStage,
      lastDownload: downloads.lastDownload
    };
  }
}
