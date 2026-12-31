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
  @State intervalTtl: number = AppSettings.DEDUP_TTL_3S;
  private sizeItems: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.size_s') },
    { text: $r('app.string.size_m') },
    { text: $r('app.string.size_l') }
  ]);
  private intervalItems: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.interval_1s') },
    { text: $r('app.string.interval_3s') },
    { text: $r('app.string.interval_5s') }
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

  /** 扫码间隔值 → 分段按钮下标（1s=0, 3s=1, 5s=2） */
  private intervalIndex(ttl: number): number {
    if (ttl === AppSettings.DEDUP_TTL_1S) {
      return 0;
    }
    if (ttl === AppSettings.DEDUP_TTL_5S) {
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
    this.intervalTtl = AppSettings.getDedupTtl();
  }

  private getString(res: Resource): string {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return '';
    }
    return context.resourceManager.getStringSync(res.id);
  }

  private showToast(res: Resource): void {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return;
    }
    try {
      const text = context.resourceManager.getStringSync(res.id);
      this.getUIContext().getPromptAction().showToast({ message: text });
    } catch (err) {
      // ignore
    }
  }

  /** 用系统默认浏览器打开链接，失败时提示 */
  private openInBrowser(url: string): void {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return;
    }
    try {
      context.openLink(url).catch(() => {
        this.showToast($r('app.string.settings_coming_soon'));
      });
    } catch (err) {
      this.showToast($r('app.string.settings_coming_soon'));
    }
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

      Text(this.getString($r('app.string.setting_scan_interval')))
        .fontSize(14)
        .fontColor($r('app.color.color_text_primary'))
        .width('100%')
        .margin({ top: 12, bottom: 6 })
      CapsuleSegmentButtonV2({
        items: this.intervalItems,
        selectedIndex: this.intervalIndex(this.intervalTtl),
        backgroundSystemMaterial: new uiMaterial.ImmersiveMaterial(),
        $selectedIndex: (index: number) => {
          const ttl = index === 0 ? AppSettings.DEDUP_TTL_1S :
            (index === 2 ? AppSettings.DEDUP_TTL_5S : AppSettings.DEDUP_TTL_3S);
          this.intervalTtl = ttl;
          AppSettings.setDedupTtl(ttl);
        }
      })
      .width('100%')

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

      // 历史保留时长：标签 + 右侧码图缓存说明小字
      Row() {
        Text(this.getString($r('app.string.setting_retention')))
          .fontSize(14)
          .fontColor($r('app.color.color_text_primary'))
          .layoutWeight(1)
        Text(this.getString($r('app.string.setting_retention_hint')))
          .fontSize(11)
          .fontColor($r('app.color.color_text_hint'))
      }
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

      // ===== 下方入口区：三条带底色的横向长条入口（图标统一 24x24 槽位，文字对齐） =====

      // 邀请测试：跳转 AppGallery 邀请页
      Row() {
        Column() {
          SymbolGlyph($r('sys.symbol.person'))
            .fontSize(22)
            .fontColor([$r('app.color.color_primary')])
        }
        .width(24)
        .height(24)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .margin({ right: 10 })
        Text(this.getString($r('app.string.settings_join_test')))
          .fontSize(14)
          .fontColor($r('app.color.color_text_primary'))
          .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([$r('app.color.color_text_hint')])
      }
      .width('100%')
      .height(44)
      .padding({ left: 12, right: 12 })
      .borderRadius(12)
      .backgroundColor($r('app.color.color_tag_bg'))
      .margin({ top: 12 })
      .onClick(() => {
        this.openInBrowser('https://appgallery.huawei.com/apptest/4XQD8HehxVD');
      })

      // hnyqwq 应用下载中心：logo 为网络图片（需 INTERNET 权限），点击打开下载页
      Row() {
        Image('https://app.hnyqwq.cn/png/CIcon.png')
          .width(24)
          .height(24)
          .borderRadius(6)
          .margin({ right: 10 })
        Text(this.getString($r('app.string.settings_download_center')))
          .fontSize(14)
          .fontColor($r('app.color.color_text_primary'))
          .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([$r('app.color.color_text_hint')])
      }
      .width('100%')
      .height(44)
      .padding({ left: 12, right: 12 })
      .borderRadius(12)
      .backgroundColor($r('app.color.color_tag_bg'))
      .margin({ top: 8 })
      .onClick(() => {
        this.openInBrowser('https://download.hnyqwq.cn/');
      })

      // 隐私协议：跳转 AppGallery 协议页
      Row() {
        Column() {
          SymbolGlyph($r('sys.symbol.doc_text'))
            .fontSize(22)
            .fontColor([$r('app.color.color_primary')])
        }
        .width(24)
        .height(24)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .margin({ right: 10 })
        Text(this.getString($r('app.string.settings_privacy')))
          .fontSize(14)
          .fontColor($r('app.color.color_text_primary'))
          .layoutWeight(1)
        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(14)
          .fontColor([$r('app.color.color_text_hint')])
      }
      .width('100%')
      .height(44)
      .padding({ left: 12, right: 12 })
      .borderRadius(12)
      .backgroundColor($r('app.color.color_tag_bg'))
      .margin({ top: 8 })
      .onClick(() => {
        this.openInBrowser('https://agreement-drcn.hispace.dbankcloud.cn/index.html?lang=zh&agreementId=2117513347342590400');
      })
    }
    .width('100%')
    .padding(16)
  }
}
