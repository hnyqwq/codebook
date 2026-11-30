import { abilityAccessCtrl, common, Permissions } from '@kit.AbilityKit';
import { AsyncCallback, BusinessError } from '@kit.BasicServicesKit';
import { customScan, detectBarcode, scanBarcode, scanCore } from '@kit.ScanKit';
import { CapsuleSegmentButtonV2, SegmentButtonV2Items, uiMaterial } from '@kit.ArkUI';
import { photoAccessHelper, PhotoPickerComponent, PickerController, PickerOptions, SelectMode } from '@kit.MediaLibraryKit';
import { ScanDeduper } from '../common/ScanDeduper';
import { Constants } from '../common/Constants';
import { Feedback } from '../common/Feedback';
import { PendingCode } from '../model/PendingCode';
import { CodeRecord } from '../model/CodeRecord';
import { CodeDatabase } from '../db/CodeDatabase';

/**
 * 扫码页：customScan 单次/连续扫码 + "内容+位置+TTL"三维去重 + 相册识码（安全控件） + 确认入库。
 * 关键约束：下一帧只能通过 customScan.rescan() 触发（仅在 start 的 Callback 中有效），
 * 禁止反复 stop/start（会报 7400201/1000500001）。
 */
@Component
export struct ScanPage {
  @State modeContinuous: boolean = true;
  @State permissionGranted: boolean = false;
  @State permissionAsked: boolean = false;
  @State pendingItems: PendingCode[] = [];
  @State scanStatus: string = '';
  @State cameraReady: boolean = false;
  @State showAlbumPicker: boolean = false;
  @State pickerController: PickerController = new PickerController();
  private pickerOptions: PickerOptions = new PickerOptions();
  private xComponentController: XComponentController = new XComponentController();
  private deduper: ScanDeduper = new ScanDeduper();
  scroller: Scroller = new Scroller();
  private modeItems: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.scan_single') },
    { text: $r('app.string.scan_continuous') }
  ]);
  private cameraStarted: boolean = false;
  private stopped: boolean = false;
  private cameraRetryCount: number = 0;
  private cameraRetryTimer: number = -1;
  private static readonly MAX_CAMERA_RETRY: number = 3;

  @StorageLink('currentTabIndex') @Watch('onTabChanged') currentTabIndex: number = 0;
  @StorageProp('appEvent') @Watch('onAppEvent') appEvent: number = 0;
  @StorageProp('topRectHeightPx') topRectPx: number = 0;

  private scanCallback: AsyncCallback<Array<scanBarcode.ScanResult>> =
    (err: BusinessError, data: Array<scanBarcode.ScanResult>) => {
      if (err) {
        // 相机流异常或被打断：置为未就绪并安排自动恢复（最多 MAX_CAMERA_RETRY 次）
        this.cameraStarted = false;
        this.cameraReady = false;
        this.scanStatus = getContext(this).resourceManager.getStringSync($r('app.string.scan_failed')) +
          ' (' + err.code.toString() + ')';
        this.scheduleCameraRecovery();
        return;
      }
      if (data && data.length > 0) {
        this.handleResults(data);
      }
      if (this.modeContinuous && this.permissionGranted && !this.stopped && this.cameraStarted) {
        // 连续扫码：下一帧必须由 rescan 触发，且只能在 start 的 Callback 中调用
        try {
          customScan.rescan();
        } catch (e) {
          this.cameraStarted = false;
        }
      } else if (!this.modeContinuous && this.cameraStarted) {
        this.stopCamera().catch(() => {
        });
      }
    };

  aboutToAppear(): void {
    // 安全控件选图配置：仅图片、单选；系统图库面板天然聚合多设备/云端同步图库内容
    this.pickerOptions.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
    this.pickerOptions.maxSelectNumber = Constants.ALBUM_PICK_MAX;
    this.pickerOptions.selectMode = SelectMode.SINGLE_SELECT;
    // 相机权限不在启动时申请，由用户点击"开始扫码"时触发（见 build 的 permissionAsked 分支）
  }

  aboutToDisappear(): void {
    this.stopCamera().catch(() => {
    });
  }

  onAppEvent(event: number): void {
    // 应用切后台停相机，回前台恢复
    if (event === 1) {
      this.stopCamera().catch(() => {
      });
    } else if (this.currentTabIndex === 0 && this.permissionGranted && !this.cameraStarted) {
      this.startCamera();
    }
  }

  onTabChanged(index: number): void {
    // 页面隐藏时停止相机，回来自动恢复
    if (index === 0) {
      if (this.permissionGranted && !this.cameraStarted) {
        this.startCamera();
      }
    } else {
      this.stopCamera().catch(() => {
      });
    }
  }

  async requestPermission(): Promise<void> {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return;
    }
    try {
      const atManager = abilityAccessCtrl.createAtManager();
      const result = await atManager.requestPermissionsFromUser(context,
        ['ohos.permission.CAMERA'] as Array<Permissions>);
      let granted = false;
      if (result.authResults.length > 0) {
        granted = result.authResults[0] === 0;
      }
      this.permissionGranted = granted;
      this.permissionAsked = true;
      if (granted && !this.cameraStarted) {
        this.startCamera();
      }
    } catch (err) {
      this.permissionGranted = false;
      this.permissionAsked = true;
    }
  }

  private buildScanOptions(): scanBarcode.ScanOptions {
    return {
      scanTypes: [scanCore.ScanType.ALL],
      enableMultiMode: true,
      enableAlbum: false
    };
  }

  /** 相机流异常后的延迟自动恢复：防重入，连续失败超过上限后停止重试 */
  private scheduleCameraRecovery(): void {
    if (this.cameraRetryTimer >= 0) {
      return;
    }
    if (this.cameraRetryCount >= ScanPage.MAX_CAMERA_RETRY) {
      this.scanStatus = this.getString($r('app.string.scan_failed')) +
        ' (' + ScanPage.MAX_CAMERA_RETRY.toString() + 'x)';
      return;
    }
    this.cameraRetryCount++;
    this.cameraRetryTimer = setTimeout(() => {
      this.cameraRetryTimer = -1;
      if (this.currentTabIndex === 0 && this.permissionGranted && !this.cameraStarted && !this.stopped) {
        this.startCamera();
      }
    }, 2000);
  }

  private startCamera(): void {
    if (this.cameraStarted) {
      return;
    }
    this.cameraStarted = true;
    this.stopped = false;
    try {
      customScan.init(this.buildScanOptions());
    } catch (e) {
      this.cameraStarted = false;
      this.scheduleCameraRecovery();
      return;
    }
    const viewControl: customScan.ViewControl = {
      width: Constants.CAMERA_WIDTH_VP,
      height: Constants.CAMERA_HEIGHT_VP,
      surfaceId: ''
    };
    let surfaceId: string = '';
    try {
      surfaceId = this.xComponentController.getXComponentSurfaceId();
    } catch (e) {
      this.cameraStarted = false;
      this.scheduleCameraRecovery();
      return;
    }
    viewControl.surfaceId = surfaceId;
    if (!this.cameraStarted || this.stopped) {
      return;
    }
    try {
      customScan.start(viewControl, this.scanCallback);
      this.cameraReady = true;
      this.cameraRetryCount = 0;
      this.scanStatus = '';
    } catch (e) {
      this.cameraStarted = false;
      this.scheduleCameraRecovery();
    }
  }

  private stopCamera(): Promise<void> {
    this.stopped = true;
    this.cameraReady = false;
    if (this.cameraRetryTimer >= 0) {
      clearTimeout(this.cameraRetryTimer);
      this.cameraRetryTimer = -1;
    }
    this.cameraRetryCount = 0;
    if (!this.cameraStarted) {
      return Promise.resolve();
    }
    this.cameraStarted = false;
    return customScan.stop().then(async () => {
      await customScan.release();
    }).catch(() => {
      // 停止失败也视为已停，避免状态卡死
    });
  }

  private handleResults(data: Array<scanBarcode.ScanResult>): void {
    const now = Date.now();
    this.deduper.cleanup(now);
    let freshCount = 0;
    for (let i = 0; i < data.length; i++) {
      const result = data[i];
      const value = result.originalValue;
      if (value === undefined || value === null || value.length === 0) {
        continue;
      }
      const rect = result.scanCodeRect;
      const rectLeft: number | undefined = rect ? rect.left : undefined;
      const rectTop: number | undefined = rect ? rect.top : undefined;
      const rectRight: number | undefined = rect ? rect.right : undefined;
      const rectBottom: number | undefined = rect ? rect.bottom : undefined;
      const accepted = this.deduper.accept(value, rectLeft, rectTop, rectRight, rectBottom, now);
      if (!accepted) {
        continue;
      }
      freshCount++;
      this.mergePending(value, ScanPage.typeToString(result.scanType));
    }
    if (freshCount > 0) {
      // 扫码回调只负责"识别"，数量累加由用户点"确认入库"触发
      Feedback.onScanResult();
      this.pendingItems = this.pendingItems.slice();
    }
  }

  private mergePending(code: string, type: string): void {
    let found = false;
    for (let i = 0; i < this.pendingItems.length; i++) {
      if (this.pendingItems[i].code === code) {
        this.pendingItems[i].count++;
        found = true;
        break;
      }
    }
    if (!found) {
      this.pendingItems.push(new PendingCode(code, type));
    }
  }

  private static typeToString(scanType: number): string {
    if (scanType === scanCore.ScanType.QR_CODE) {
      return 'QR_CODE';
    }
    if (scanType === scanCore.ScanType.EAN13_CODE) {
      return 'EAN_13';
    }
    if (scanType === scanCore.ScanType.EAN8_CODE) {
      return 'EAN_8';
    }
    if (scanType === scanCore.ScanType.UPC_A_CODE) {
      return 'UPC_A';
    }
    if (scanType === scanCore.ScanType.UPC_E_CODE) {
      return 'UPC_E';
    }
    if (scanType === scanCore.ScanType.CODE39_CODE) {
      return 'CODE_39';
    }
    if (scanType === scanCore.ScanType.CODE93_CODE) {
      return 'CODE_93';
    }
    if (scanType === scanCore.ScanType.CODE128_CODE) {
      return 'CODE_128';
    }
    if (scanType === scanCore.ScanType.ITF14_CODE) {
      return 'ITF_14';
    }
    if (scanType === scanCore.ScanType.PDF417_CODE) {
      return 'PDF_417';
    }
    if (scanType === scanCore.ScanType.DATAMATRIX_CODE) {
      return 'DATA_MATRIX';
    }
    if (scanType === scanCore.ScanType.AZTEC_CODE) {
      return 'AZTEC';
    }
    return 'CODE_' + scanType.toString();
  }

  private decodeFromUri(uri: string): void {
    const inputImage: detectBarcode.InputImage = { uri: uri };
    const options: scanBarcode.ScanOptions = {
      scanTypes: [scanCore.ScanType.ALL],
      enableMultiMode: true,
      enableAlbum: false
    };
    detectBarcode.decode(inputImage, options).then((results: Array<scanBarcode.ScanResult>) => {
      if (results && results.length > 0) {
        for (let i = 0; i < results.length; i++) {
          const value = results[i].originalValue;
          if (value !== undefined && value !== null && value.length > 0) {
            this.mergePending(value, ScanPage.typeToString(results[i].scanType));
          }
        }
        this.pendingItems = this.pendingItems.slice();
        Feedback.onScanResult();
      } else {
        this.scanStatus = this.getString($r('app.string.album_no_result'));
      }
    }).catch(() => {
      this.scanStatus = this.getString($r('app.string.album_pick_failed'));
    });
  }

  private toggleAlbumPicker(): void {
    this.showAlbumPicker = !this.showAlbumPicker;
  }

  private async confirmImport(): Promise<void> {
    if (this.pendingItems.length === 0) {
      return;
    }
    const now = Date.now();
    try {
      for (let i = 0; i < this.pendingItems.length; i++) {
        const item = this.pendingItems[i];
        await CodeDatabase.insertCode(new CodeRecord(item.code, item.type, '', now, ''));
      }
      this.pendingItems = [];
      this.deduper.reset();
      this.scanStatus = this.getString($r('app.string.scan_saved_toast'));
    } catch (err) {
      this.scanStatus = 'DB error';
    }
  }

  private getString(res: Resource): string {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return '';
    }
    return context.resourceManager.getStringSync(res.id);
  }

  /** 顶部安全边距：状态栏实际高度（px→vp） + 标题栏预留高度 */
  private topClearance(): Length {
    return px2vp(this.topRectPx) + Constants.TITLE_BAR_CLEARANCE_VP;
  }

  build() {
    Column() {
      // 模式切换（分段按钮） + 相册
      Row() {
        CapsuleSegmentButtonV2({
          items: this.modeItems,
          selectedIndex: this.modeContinuous ? 1 : 0,
          backgroundSystemMaterial: new uiMaterial.ImmersiveMaterial(),
          $selectedIndex: (index: number) => {
            this.modeContinuous = index === 1;
          }
        })
        Button(this.getString($r('app.string.scan_album')))
          .fontSize(13)
          .height(32)
          .backgroundColor($r('app.color.color_tag_bg'))
          .fontColor($r('app.color.color_primary'))
          .borderRadius(16)
          .margin({ left: 12 })
          .onClick(() => {
            this.toggleAlbumPicker();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 8 })

      // 安全控件图库面板：用户点击选择即获得临时授权，无需媒体读权限
      if (this.showAlbumPicker) {
        PhotoPickerComponent({
          pickerOptions: this.pickerOptions,
          pickerController: this.pickerController,
          onSelect: (uri: string) => {
            if (uri !== undefined && uri !== null && uri.length > 0) {
              this.decodeFromUri(uri);
            }
          }
        })
          .height(Constants.ALBUM_PICKER_HEIGHT_VP)
          .borderRadius(12)
          .clip(true)
          .margin({ left: 16, right: 16 })
      }

      // 相机预览（未授权时显示权限覆盖层，点击覆盖层才申请相机权限）
      Stack({ alignContent: Alignment.Center }) {
        if (this.permissionGranted) {
          XComponent({
            id: 'scanCamera',
            type: XComponentType.SURFACE,
            controller: this.xComponentController
          })
            .onLoad(() => {
              if (this.permissionGranted && !this.cameraStarted) {
                this.startCamera();
              }
            })
            .onDestroy(() => {
              this.stopCamera().catch(() => {
              });
            })
            .width('100%')
            .height(Constants.CAMERA_HEIGHT_VP)
          if (!this.cameraReady) {
            Text(this.getString($r('app.string.scan_starting')))
              .fontSize(13)
              .fontColor('#FFFFFF')
          }
        } else {
          Column() {
            SymbolGlyph($r('sys.symbol.qrcode'))
              .fontSize(48)
              .fontColor(['#FFFFFF'])
              .opacity(0.6)
              .margin({ bottom: 16 })
            if (!this.permissionAsked) {
              Button(this.getString($r('app.string.scan_start_gate')))
                .fontSize(15)
                .height(40)
                .padding({ left: 28, right: 28 })
                .backgroundColor('#FFFFFF')
                .fontColor('#000000')
                .onClick(() => {
                  this.requestPermission();
                })
            } else {
              Text(this.getString($r('app.string.perm_granting')))
                .fontSize(13)
                .fontColor('#FFFFFF')
              if (!this.permissionGranted) {
                Button(this.getString($r('app.string.perm_retry')))
                  .fontSize(13)
                  .height(36)
                  .margin({ top: 12 })
                  .backgroundColor('#FFFFFF')
                  .fontColor('#000000')
                  .onClick(() => {
                    this.requestPermission();
                  })
              }
            }
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
        }
      }
      .width('92%')
      .height(Constants.CAMERA_HEIGHT_VP)
      .borderRadius(16)
      .clip(true)
      .backgroundColor('#000000')

      Text(this.scanStatus.length > 0 ? this.scanStatus : this.getString($r('app.string.scan_hint')))
        .fontSize(12)
        .fontColor($r('app.color.color_text_hint'))
        .margin({ top: 8 })

      // 待入库列表
      Row() {
        Text(this.getString($r('app.string.scan_pending_title')) + ' (' + this.pendingItems.length.toString() + ')')
          .fontSize(14)
          .fontWeight(FontWeight.Bold)
          .fontColor($r('app.color.color_text_primary'))
          .layoutWeight(1)
        Button(this.getString($r('app.string.scan_import')))
          .fontSize(13)
          .height(32)
          .backgroundColor($r('app.color.color_primary'))
          .fontColor('#FFFFFF')
          .borderRadius(16)
          .enabled(this.pendingItems.length > 0)
          .opacity(this.pendingItems.length > 0 ? 1 : 0.4)
          .onClick(() => {
            this.confirmImport();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 4 })

      if (this.pendingItems.length === 0) {
        Text(this.getString($r('app.string.scan_no_pending')))
          .fontSize(13)
          .fontColor($r('app.color.color_text_hint'))
          .padding(16)
      } else {
        List({ scroller: this.scroller }) {
          ForEach(this.pendingItems, (item: PendingCode, index: number) => {
            ListItem() {
              Row() {
                Column() {
                  Text(item.code)
                    .fontSize(14)
                    .fontColor($r('app.color.color_text_primary'))
                    .maxLines(2)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(item.type)
                    .fontSize(11)
                    .fontColor($r('app.color.color_text_hint'))
                    .margin({ top: 2 })
                }
                .alignItems(HorizontalAlign.Start)
                .layoutWeight(1)

                Text('x' + item.count.toString())
                  .fontSize(14)
                  .fontWeight(FontWeight.Bold)
                  .fontColor($r('app.color.color_primary'))
                Text('✕')
                  .fontSize(14)
                  .fontColor($r('app.color.color_text_hint'))
                  .margin({ left: 12 })
                  .onClick(() => {
                    this.pendingItems.splice(index, 1);
                    this.pendingItems = this.pendingItems.slice();
                  })
              }
              .width('100%')
              .padding(12)
            }
          }, (item: PendingCode, index: number) => item.code + '_' + index)
        }
        .width('92%')
        .layoutWeight(1)
        .borderRadius(12)
        .backgroundColor($r('app.color.color_card'))
        .margin({ bottom: 12 })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: this.topClearance(), bottom: Constants.TAB_BAR_CLEARANCE_VP })
  }
}
