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
  @State importedCount: number = 0;
  @State cameraReady: boolean = false;
  @State showAlbumPicker: boolean = false;
  @State surfaceOn: boolean = true;
  @State importing: boolean = false;
  @State customScanActive: boolean = false;
  @State scanPaused: boolean = false;
  @State singleCustomPending: boolean = false;
  private zoomBase: number = 1;
  @State previewWidthVp: number = Constants.CAMERA_WIDTH_VP;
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
      try {
        if (data && data.length > 0) {
          this.handleResults(data);
        }
      } catch (e) {
        // 结果处理异常（如设置读取失败）不允许中断取流，否则预览会卡死
      } finally {
        if (this.modeContinuous && this.permissionGranted && !this.stopped && this.cameraStarted) {
          // 连续扫码：下一帧必须由 rescan 触发，且只能在 start 的 Callback 中调用
          try {
            customScan.rescan();
          } catch (e) {
            this.cameraStarted = false;
            this.scheduleCameraRecovery();
          }
        } else if (!this.modeContinuous && this.cameraStarted) {
          // 单次扫码：识别到一个立即停流并回到选项视图
          this.surfaceOn = false;
          this.customScanActive = false;
          this.stopCamera().catch(() => {
          });
        }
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
    } else if (this.currentTabIndex === 0 && this.permissionGranted && !this.cameraStarted && !this.scanPaused
      && (this.modeContinuous || this.customScanActive)) {
      this.startCamera();
    }
  }

  onTabChanged(index: number): void {
    // 页面隐藏时停止相机，回来自动恢复
    if (index === 0) {
      if (this.permissionGranted && !this.cameraStarted && !this.scanPaused
        && (this.modeContinuous || this.customScanActive)) {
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
      if (granted && this.modeContinuous) {
        this.startCamera();
      } else if (granted && this.singleCustomPending) {
        // 单次模式：授权后直接进入自定义扫码，无需二次点击
        this.singleCustomPending = false;
        this.customScanActive = true;
        this.surfaceOn = true;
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
      if (this.currentTabIndex === 0 && this.permissionGranted && !this.cameraStarted && !this.stopped
        && !this.scanPaused && (this.modeContinuous || this.customScanActive)) {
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
      width: Math.round(this.previewWidthVp),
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
      // 扫码回调只负责"识别"，同码由 mergePending 去重（不累计次数），入库由用户点"确认入库"触发
      Feedback.onScanResult();
      this.importedCount = 0;
      this.pendingItems = this.pendingItems.slice();
    }
  }

  private mergePending(code: string, type: string): void {
    // 不按次数累加：同码已在待入库列表时直接忽略，快速连扫不会涨数
    for (let i = 0; i < this.pendingItems.length; i++) {
      if (this.pendingItems[i].code === code) {
        return;
      }
    }
    this.pendingItems.push(new PendingCode(code, type));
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
        this.importedCount = 0;
        Feedback.onScanResult();
      } else {
        this.scanStatus = this.getString($r('app.string.album_no_result'));
      }
    }).catch(() => {
      this.scanStatus = this.getString($r('app.string.album_pick_failed'));
    });
  }

  /** 单次模式选项一：Scan Kit 默认界面扫码（系统安全扫码 UI，应用侧无需相机权限） */
  private startSafeScan(): void {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return;
    }
    const options = this.buildScanOptions();
    scanBarcode.startScanForResult(context, options)
      .then((result: scanBarcode.ScanResult) => {
        const value = result.originalValue;
        if (value !== undefined && value !== null && value.length > 0) {
          this.mergePending(value, ScanPage.typeToString(result.scanType));
          this.pendingItems = this.pendingItems.slice();
          this.importedCount = 0;
          Feedback.onScanResult();
        } else {
          this.scanStatus = this.getString($r('app.string.album_no_result'));
        }
      })
      .catch(() => {
        // 用户取消或系统扫码失败：静默返回
      });
  }

  /** 单次模式选项二：挂载自定义相机控件（customScan） */
  private startCustomSingleScan(): void {
    if (!this.permissionAsked) {
      // 未申请过权限：先申请，授权后在 requestPermission 中直接续起，无需二次点击
      this.singleCustomPending = true;
      this.requestPermission();
      return;
    }
    this.customScanActive = true;
    this.surfaceOn = true;
  }

  private toggleAlbumPicker(): void {
    this.showAlbumPicker = !this.showAlbumPicker;
  }

  /** 连续扫码暂停/恢复：暂停停流，恢复重新起流（仅本页可见且已授权时生效） */
  private togglePauseScan(): void {
    if (this.scanPaused) {
      this.scanPaused = false;
      if (this.currentTabIndex === 0 && this.permissionGranted) {
        this.startCamera();
      }
    } else {
      this.scanPaused = true;
      this.stopCamera().catch(() => {
      });
    }
  }

  private async confirmImport(): Promise<void> {
    if (this.importing || this.pendingItems.length === 0) {
      return;
    }
    this.importing = true;
    try {
      // 不按次数累加：库里已存在的同码直接跳过，快速连扫不会产生重复记录（定向查询，避免整表加载）
      const pendingCodes: string[] = [];
      for (let i = 0; i < this.pendingItems.length; i++) {
        pendingCodes.push(this.pendingItems[i].code);
      }
      const existingSet: Set<string> = await CodeDatabase.getExistingCodes(pendingCodes);
      const records: CodeRecord[] = [];
      for (let i = 0; i < this.pendingItems.length; i++) {
        const item = this.pendingItems[i];
        if (!existingSet.has(item.code)) {
          records.push(new CodeRecord(item.code, item.type, '', Date.now(), ''));
        }
      }
      if (records.length > 0) {
        await CodeDatabase.insertCodes(records);
        this.scanStatus = '';
      } else {
        this.scanStatus = this.getString($r('app.string.scan_dup_skipped'));
      }
      this.pendingItems = [];
      this.deduper.reset();
      this.importedCount = records.length;
    } catch (err) {
      this.scanStatus = 'DB error';
    } finally {
      this.importing = false;
    }
  }

  private getString(res: Resource): string {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return '';
    }
    return context.resourceManager.getStringSync(res.id);
  }

  private getStringFmt(res: Resource, value: number): string {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return '';
    }
    return context.resourceManager.getStringSync(res, value);
  }

  /** 单次模式的两个扫码入口：安全扫码（免相机权限）+ 自定义控件扫码，直接摆进预览区 */
  @Builder
  singleOptions() {
    Column() {
      SymbolGlyph($r('sys.symbol.qrcode'))
        .fontSize(48)
        .fontColor(['#FFFFFF'])
        .opacity(0.6)
        .margin({ bottom: 16 })
      Button(this.getString($r('app.string.scan_single_safe')))
        .width('80%')
        .fontSize(15)
        .height(40)
        .margin({ bottom: 12 })
        .backgroundColor($r('app.color.color_primary'))
        .fontColor('#FFFFFF')
        .onClick(() => {
          this.startSafeScan();
        })
      Button(this.getString($r('app.string.scan_single_custom')))
        .width('80%')
        .fontSize(15)
        .height(40)
        .backgroundColor($r('app.color.color_tag_bg'))
        .fontColor($r('app.color.color_primary'))
        .onClick(() => {
          this.startCustomSingleScan();
        })
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Scroll(this.scroller) {
      Column() {
      // 模式切换（分段按钮） + 相册
      Row() {
        CapsuleSegmentButtonV2({
          items: this.modeItems,
          selectedIndex: this.modeContinuous ? 1 : 0,
          backgroundSystemMaterial: new uiMaterial.ImmersiveMaterial(),
          $selectedIndex: (index: number) => {
            const toContinuous = index === 1;
            if (toContinuous && !this.modeContinuous) {
              // 切回连续：重新挂载 surface，onLoad 后自动启动相机
              this.customScanActive = true;
              this.surfaceOn = true;
            }
            if (!toContinuous && this.modeContinuous) {
              // 切到单次：停流并回到选项视图
              this.customScanActive = false;
              this.surfaceOn = false;
              this.stopCamera().catch(() => {
              });
            }
            this.modeContinuous = toContinuous;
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
          if (!this.modeContinuous && !this.customScanActive) {
            // 单次模式：两个扫码入口直接展示，点自定义入口即开扫
            this.singleOptions()
          } else if (this.surfaceOn) {
            XComponent({
              id: 'scanCamera',
              type: XComponentType.SURFACE,
              controller: this.xComponentController
            })
              .onLoad(() => {
                if (this.permissionGranted && !this.cameraStarted && !this.scanPaused) {
                  this.startCamera();
                }
              })
              .onDestroy(() => {
                this.stopCamera().catch(() => {
                });
              })
              .onAreaChange((_old: Area, newArea: Area) => {
                // 实测组件宽度（vp），保证 ViewControl 与 XComponent 尺寸一致
                this.previewWidthVp = Number(newArea.width);
              })
              .gesture(
                PinchGesture({ fingers: 2 })
                  .onActionStart((_event: GestureEvent) => {
                    // 仅在捏合开始时捕获基准倍率：event.scale 是相对起点的累计比值，
                    // 更新过程中不能反复乘上会变化的基值，否则倍率复合失控
                    if (this.cameraStarted) {
                      try {
                        this.zoomBase = customScan.getZoom();
                      } catch (e) {
                        this.zoomBase = 1;
                      }
                    }
                  })
                  .onActionUpdate((event: GestureEvent) => {
                    if (!this.cameraStarted) {
                      return;
                    }
                    // 双指缩放：目标 = 起始倍率 × 累计比值，1~10 倍，精度两位小数
                    const target = Math.min(10, Math.max(1, Number((this.zoomBase * event.scale).toFixed(2))));
                    try {
                      customScan.setZoom(target);
                    } catch (e) {
                      // 相机已停止等场景忽略
                    }
                  })
              )
              .width('100%')
              .height(Constants.CAMERA_HEIGHT_VP)
            if (!this.cameraReady) {
              Text(this.getString($r('app.string.scan_starting')))
                .fontSize(13)
                .fontColor('#FFFFFF')
            }
            if (this.scanPaused) {
              // 暂停中：相机画面整体玻璃模糊 + 提示文案
              Column() {
                SymbolGlyph($r('sys.symbol.pause'))
                  .fontSize(36)
                  .fontColor(['#FFFFFF'])
                  .margin({ bottom: 8 })
                Text(this.getString($r('app.string.scan_pausing')))
                  .fontSize(15)
                  .fontColor('#FFFFFF')
              }
              .width('100%')
              .height('100%')
              .justifyContent(FlexAlign.Center)
              .backgroundBlurStyle(BlurStyle.Thick)
              .backgroundColor('#33000000')
            }
          } else {
            // 自定义单次结束后回到选项视图，可直接再次开扫
            this.singleOptions()
          }
        } else {
          Column() {
            if (!this.modeContinuous) {
              // 单次：未授权也直接展示两个入口（安全扫码无需相机权限），
              // 点自定义入口申请权限，授权后自动续起
              this.singleOptions()
              if (this.permissionAsked && !this.permissionGranted) {
                Text(this.getString($r('app.string.perm_denied')))
                  .fontSize(12)
                  .fontColor('#FFFFFF')
                  .opacity(0.8)
                  .margin({ top: 12 })
                Button(this.getString($r('app.string.perm_retry')))
                  .fontSize(13)
                  .height(36)
                  .margin({ top: 8 })
                  .backgroundColor('#FFFFFF')
                  .fontColor('#000000')
                  .onClick(() => {
                    this.requestPermission();
                  })
              }
            } else {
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
        if (this.modeContinuous && this.permissionGranted) {
          Button(this.getString(this.scanPaused ? $r('app.string.scan_resume') : $r('app.string.scan_pause')))
            .fontSize(13)
            .height(32)
            .backgroundColor($r('app.color.color_tag_bg'))
            .fontColor($r('app.color.color_primary'))
            .borderRadius(16)
            .margin({ right: 8 })
            .onClick(() => {
              this.togglePauseScan();
            })
        }
        Button(this.getString($r('app.string.scan_import')))
          .fontSize(13)
          .height(32)
          .backgroundColor($r('app.color.color_primary'))
          .fontColor('#FFFFFF')
          .borderRadius(16)
          .enabled(this.pendingItems.length > 0 && !this.importing)
          .opacity(this.pendingItems.length > 0 && !this.importing ? 1 : 0.4)
          .onClick(() => {
            this.confirmImport();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 12, bottom: 4 })

      if (this.pendingItems.length === 0) {
        if (this.importedCount > 0) {
          // 入库成功反馈：明确"入到了历史"，并提供一键跳转
          Row() {
            Text(this.getStringFmt($r('app.string.scan_imported_count'), this.importedCount))
              .fontSize(14)
              .fontColor($r('app.color.color_text_primary'))
              .layoutWeight(1)
            Button(this.getString($r('app.string.scan_goto_history')))
              .fontSize(13)
              .height(32)
              .backgroundColor($r('app.color.color_tag_bg'))
              .fontColor($r('app.color.color_primary'))
              .borderRadius(16)
              .onClick(() => {
                AppStorage.setOrCreate<number>('requestSwitchTab', 2);
              })
          }
          .width('92%')
          .padding(12)
          .borderRadius(12)
          .backgroundColor($r('app.color.color_card'))
          .margin({ bottom: 12 })
        } else {
          Text(this.getString($r('app.string.scan_no_pending')))
            .fontSize(13)
            .fontColor($r('app.color.color_text_hint'))
            .padding(16)
        }
      } else {
        Column() {
          ForEach(this.pendingItems, (item: PendingCode, index: number) => {
            Row() {
              Column() {
                Text(item.code)
                  .fontSize(14)
                  .fontColor($r('app.color.color_text_primary'))
                Text(item.type)
                  .fontSize(11)
                  .fontColor($r('app.color.color_text_hint'))
                  .margin({ top: 2 })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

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
          }, (item: PendingCode, index: number) => item.code + '_' + index)
        }
        .width('92%')
        .borderRadius(12)
        .backgroundColor($r('app.color.color_card'))
        .margin({ bottom: 12 })
      }
      }
      .width('100%')
      .padding({
        left: 0,
        right: 0,
        top: 55,
        bottom: Constants.TAB_BAR_CLEARANCE_VP
      })
    }
    .scrollBar(BarState.Off)
    .clip(false)
    .edgeEffect(EdgeEffect.Spring)
    .width('100%')
    .height('100%')
  }
}
