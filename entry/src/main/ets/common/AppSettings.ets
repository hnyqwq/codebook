import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';

/**
 * 全局设置：扫码震动/声音反馈、默认码图尺寸、历史保留时长。
 * 基于 Preferences 持久化。
 */
export class AppSettings {
  static readonly KEY_VIBRATE: string = 'feedback_vibrate';
  static readonly KEY_SOUND: string = 'feedback_sound';
  static readonly KEY_QR_SIZE: string = 'default_qr_size';
  static readonly KEY_RETENTION_DAYS: string = 'history_retention_days';
  static readonly KEY_DEDUP_TTL: string = 'continuous_scan_ttl';

  static readonly QR_SIZE_S: number = 240;
  static readonly QR_SIZE_M: number = 360;
  static readonly QR_SIZE_L: number = 480;

  static readonly RETENTION_DAYS_7: number = 7;
  static readonly RETENTION_DAYS_30: number = 30;
  static readonly RETENTION_DAYS_90: number = 90;
  static readonly RETENTION_FOREVER: number = 0;

  // 连续扫码间隔：同码在 TTL 窗口内不重复放行
  static readonly DEDUP_TTL_1S: number = 1000;
  static readonly DEDUP_TTL_3S: number = 3000;
  static readonly DEDUP_TTL_5S: number = 5000;

  private static store: preferences.Preferences | null = null;

  static async init(context: common.UIAbilityContext): Promise<void> {
    if (AppSettings.store !== null) {
      return;
    }
    AppSettings.store = await preferences.getPreferences(context, 'codebook_settings');
  }

  private static getStore(): preferences.Preferences | null {
    return AppSettings.store;
  }

  static getVibrate(): boolean {
    const store = AppSettings.getStore();
    if (store === null) {
      return true;
    }
    return store.getSync(AppSettings.KEY_VIBRATE, true) as boolean;
  }

  static setVibrate(value: boolean): void {
    const store = AppSettings.getStore();
    if (store === null) {
      return;
    }
    store.putSync(AppSettings.KEY_VIBRATE, value);
    AppSettings.flush(store);
  }

  static getSound(): boolean {
    const store = AppSettings.getStore();
    if (store === null) {
      return true;
    }
    return store.getSync(AppSettings.KEY_SOUND, true) as boolean;
  }

  static setSound(value: boolean): void {
    const store = AppSettings.getStore();
    if (store === null) {
      return;
    }
    store.putSync(AppSettings.KEY_SOUND, value);
    AppSettings.flush(store);
  }

  static getQrSize(): number {
    const store = AppSettings.getStore();
    if (store === null) {
      return AppSettings.QR_SIZE_M;
    }
    return store.getSync(AppSettings.KEY_QR_SIZE, AppSettings.QR_SIZE_M) as number;
  }

  static setQrSize(value: number): void {
    const store = AppSettings.getStore();
    if (store === null) {
      return;
    }
    store.putSync(AppSettings.KEY_QR_SIZE, value);
    AppSettings.flush(store);
  }

  static getRetentionDays(): number {
    const store = AppSettings.getStore();
    if (store === null) {
      return AppSettings.RETENTION_FOREVER;
    }
    return store.getSync(AppSettings.KEY_RETENTION_DAYS, AppSettings.RETENTION_FOREVER) as number;
  }

  static setRetentionDays(value: number): void {
    const store = AppSettings.getStore();
    if (store === null) {
      return;
    }
    store.putSync(AppSettings.KEY_RETENTION_DAYS, value);
    AppSettings.flush(store);
  }

  static getDedupTtl(): number {
    const store = AppSettings.getStore();
    if (store === null) {
      return AppSettings.DEDUP_TTL_3S;
    }
    return store.getSync(AppSettings.KEY_DEDUP_TTL, AppSettings.DEDUP_TTL_3S) as number;
  }

  static setDedupTtl(value: number): void {
    const store = AppSettings.getStore();
    if (store === null) {
      return;
    }
    store.putSync(AppSettings.KEY_DEDUP_TTL, value);
    AppSettings.flush(store);
  }

  private static flush(store: preferences.Preferences): void {
    store.flush().catch(() => {
      // 持久化失败不影响当前会话内使用
    });
  }
}
