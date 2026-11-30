import { common } from '@kit.AbilityKit';
import { CapsuleSegmentButtonV2, SegmentButtonV2Items, uiMaterial } from '@kit.ArkUI';
import { AppSettings } from '../common/AppSettings';
import { CodeDatabase } from '../db/CodeDatabase';

/**
 * 右上角设置：扫码震动/声音反馈、默认码图尺寸、历史保留时长。
 */
@Component
export struct SettingsPanel {
  @State vibrate: boolean = true;
  @State sound: boolean = true;
  @State qrSize: number = AppSettings.QR_SIZE_M;
  @State retentionDays: number = AppSettings.RETENTION_FOREVER;
  private sizeItems: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.size_s') },
    { text: $r('app.string.size_m') },
    { text: $r('app.string.size_l') }
  ]);
  private retentionItems: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.retention_forever') },
    { text: $r('app.string.retention_7') },
    { text: $r('app.string.retention_30') },
    { text: $r('app.string.retention_90') }
  ]);

  /** 码图尺寸值 → 分段按钮下标（S=0, M=1, L=2） */
  private sizeIndex(size: number): number {
    if (size === AppSettings.QR_SIZE_S) {
      return 0;
    }
    if (size === AppSettings.QR_SIZE_L) {
      return 2;
    }
    return 1;
  }

  /** 保留时长值 → 分段按钮下标（永久/7/30/90） */
  private retentionIndex(days: number): number {
    if (days === AppSettings.RETENTION_DAYS_7) {
      return 1;
    }
    if (days === AppSettings.RETENTION_DAYS_30) {
      return 2;
    }
    if (days === AppSettings.RETENTION_DAYS_90) {
      return 3;
    }
    return 0;
  }

  aboutToAppear(): void {
    this.vibrate = AppSettings.getVibrate();
    this.sound = AppSettings.getSound();
    this.qrSize = AppSettings.getQrSize();
    this.retentionDays = AppSettings.getRetentionDays();
  }

  private getString(res: Resource): string {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return '';
    }
    return context.resourceManager.getStringSync(res.id);
  }

  build() {
    Column() {
      Text(this.getString($r('app.string.settings')))
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.color_text_primary'))
        .width('100%')
        .textAlign(TextAlign.Center)
        .margin({ bottom: 16 })

      Row() {
        Text(this.getString($r('app.string.setting_feedback_vibrate')))
          .fontSize(14)
          .fontColor($r('app.color.color_text_primary'))
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.vibrate })
          .onChange((isOn: boolean) => {
            this.vibrate = isOn;
            AppSettings.setVibrate(isOn);
          })
      }
      .width('100%')
      .padding({ top: 8, bottom: 8 })

      Row() {
        Text(this.getString($r('app.string.setting_feedback_sound')))
          .fontSize(14)
          .fontColor($r('app.color.color_text_primary'))
          .layoutWeight(1)
        Toggle({ type: ToggleType.Switch, isOn: this.sound })
          .onChange((isOn: boolean) => {
            this.sound = isOn;
            AppSettings.setSound(isOn);
          })
      }
      .width('100%')
      .padding({ top: 8, bottom: 8 })

      Text(this.getString($r('app.string.setting_qr_size')))
        .fontSize(14)
        .fontColor($r('app.color.color_text_primary'))
        .width('100%')
        .margin({ top: 12, bottom: 6 })
      CapsuleSegmentButtonV2({
        items: this.sizeItems,
        selectedIndex: this.sizeIndex(this.qrSize),
        backgroundSystemMaterial: new uiMaterial.ImmersiveMaterial(),
        $selectedIndex: (index: number) => {
          const size = index === 0 ? AppSettings.QR_SIZE_S :
            (index === 2 ? AppSettings.QR_SIZE_L : AppSettings.QR_SIZE_M);
          this.qrSize = size;
          AppSettings.setQrSize(size);
        }
      })
      .width('100%')

      Text(this.getString($r('app.string.setting_retention')))
        .fontSize(14)
        .fontColor($r('app.color.color_text_primary'))
        .width('100%')
        .margin({ top: 12, bottom: 6 })
      CapsuleSegmentButtonV2({
        items: this.retentionItems,
        selectedIndex: this.retentionIndex(this.retentionDays),
        backgroundSystemMaterial: new uiMaterial.ImmersiveMaterial(),
        $selectedIndex: (index: number) => {
          const days = index === 1 ? AppSettings.RETENTION_DAYS_7 :
            (index === 2 ? AppSettings.RETENTION_DAYS_30 :
            (index === 3 ? AppSettings.RETENTION_DAYS_90 : AppSettings.RETENTION_FOREVER));
          this.retentionDays = days;
          AppSettings.setRetentionDays(days);
          CodeDatabase.applyRetention().catch(() => {
          });
        }
      })
      .width('100%')
    }
    .width('100%')
    .padding(16)
  }
}
