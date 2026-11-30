import { common } from '@kit.AbilityKit';
import { CapsuleSegmentButtonV2, SegmentButtonV2Items, uiMaterial } from '@kit.ArkUI';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { generateBarcode, scanCore } from '@kit.ScanKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { AppSettings } from '../common/AppSettings';
import { ExportHelper } from '../common/ExportHelper';
import { Constants } from '../common/Constants';

/**
 * 生成页：generateBarcode 生成 文本/URL/WiFi/联系人/vCard 码图；
 * 多行文本批量生成（每行一张），ImagePacker 编码后按序号写入沙箱，可打包导出。
 */
@Component
export struct GeneratePage {
  @State activeTab: number = 0;
  @State textInput: string = '';
  @State urlInput: string = '';
  @State ssid: string = '';
  @State wifiPwd: string = '';
  @State contactName: string = '';
  @State contactTel: string = '';
  @State contactOrg: string = '';
  @State vcardInput: string = '';
  @State previewPixelMap: image.PixelMap | null = null;
  @State previewContent: string = '';
  @State statusMsg: string = '';
  @State batchSize: number = 0;
  @State batchReady: boolean = false;
  @StorageProp('topRectHeightPx') topRectPx: number = 0;
  scroller: Scroller = new Scroller();
  private typeItems: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.gen_text') },
    { text: $r('app.string.gen_url') },
    { text: $r('app.string.gen_wifi') },
    { text: $r('app.string.gen_contact') },
    { text: $r('app.string.gen_vcard') }
  ]);
  private batchPaths: string[] = [];

  /** 顶部安全边距：状态栏实际高度（px→vp） + 标题栏预留高度 */
  private topClearance(): Length {
    return px2vp(this.topRectPx) + Constants.TITLE_BAR_CLEARANCE_VP;
  }

  private getQrSize(): number {
    const size = AppSettings.getQrSize();
    if (size >= AppSettings.QR_SIZE_S && size <= AppSettings.QR_SIZE_L) {
      return size;
    }
    return AppSettings.QR_SIZE_M;
  }

  private buildOptions(): generateBarcode.CreateOptions {
    const size = this.getQrSize();
    return {
      scanType: scanCore.ScanType.QR_CODE,
      height: size,
      width: size
    };
  }

  private currentContent(): string {
    if (this.activeTab === 0) {
      return this.textInput.trim();
    }
    if (this.activeTab === 1) {
      return this.urlInput.trim();
    }
    if (this.activeTab === 2) {
      if (this.ssid.trim().length === 0) {
        return '';
      }
      // 标准 WiFi 码格式（特殊字符转义，防止破坏 WIFI: 结构）
      return 'WIFI:T:WPA;S:' + GeneratePage.escapeWifi(this.ssid.trim()) +
        ';P:' + GeneratePage.escapeWifi(this.wifiPwd) + ';;';
    }
    if (this.activeTab === 3) {
      if (this.contactName.trim().length === 0) {
        return '';
      }
      // vCard 字段值：换行替换为空格，分号转义
      return 'BEGIN:VCARD\nVERSION:3.0\nFN:' + GeneratePage.escapeVCard(this.contactName.trim()) +
        '\nTEL:' + GeneratePage.escapeVCard(this.contactTel.trim()) +
        '\nORG:' + GeneratePage.escapeVCard(this.contactOrg.trim()) + '\nEND:VCARD';
    }
    return this.vcardInput.trim();
  }

  /** WiFi 码字段转义：\ → \\、; → \;、, → \,、: → \: */
  private static escapeWifi(value: string): string {
    let out = '';
    for (let i = 0; i < value.length; i++) {
      const ch = value.charAt(i);
      if (ch === '\\' || ch === ';' || ch === ',' || ch === ':') {
        out += '\\';
      }
      out += ch;
    }
    return out;
  }

  /** vCard 字段值转义：换行替换为空格，\ 与 ; , : 转义 */
  private static escapeVCard(value: string): string {
    let out = '';
    for (let i = 0; i < value.length; i++) {
      const ch = value.charAt(i);
      if (ch === '\n' || ch === '\r') {
        out += ' ';
        continue;
      }
      if (ch === '\\' || ch === ';' || ch === ',' || ch === ':') {
        out += '\\';
      }
      out += ch;
    }
    return out;
  }

  private generateOne(content: string): Promise<image.PixelMap> {
    return generateBarcode.createBarcode(content, this.buildOptions());
  }

  private async generatePreview(): Promise<void> {
    const content = this.currentContent();
    if (content.length === 0) {
      this.statusMsg = this.getString($r('app.string.gen_empty'));
      return;
    }
    // 多行文本进入批量流程
    if (this.activeTab === 0 && content.indexOf('\n') >= 0) {
      await this.generateBatch(content);
      return;
    }
    try {
      const pixelMap = await this.generateOne(content);
      this.previewPixelMap = pixelMap;
      this.previewContent = content;
      this.batchPaths = [];
      this.batchReady = false;
      this.statusMsg = this.getString($r('app.string.gen_sandbox_saved'));
      await this.saveToSandbox(content, pixelMap);
    } catch (err) {
      const businessError = err as BusinessError;
      this.statusMsg = this.getString($r('app.string.gen_export_fail')) + ' (' +
        businessError.code.toString() + ')';
    }
  }

  private async generateBatch(content: string): Promise<void> {
    const lines = content.split('\n');
    this.batchPaths = [];
    this.batchSize = 0;
    let ok = 0;
    for (let i = 0; i < lines.length; i++) {
      const line = lines[i].trim();
      if (line.length === 0) {
        continue;
      }
      try {
        const pixelMap = await this.generateOne(line);
        const path = await this.saveToSandbox(line, pixelMap);
        if (path.length > 0) {
          this.batchPaths.push(path);
          ok++;
        }
        this.batchSize = ok;
      } catch (err) {
        // 单张失败继续下一张
      }
    }
    if (ok > 0) {
      this.batchReady = true;
      this.previewPixelMap = null;
      this.previewContent = '';
      this.statusMsg = ok.toString() + this.getString($r('app.string.gen_batch_count')) +
        ' / ' + this.getString($r('app.string.gen_batch_done'));
    } else {
      this.statusMsg = this.getString($r('app.string.gen_export_fail'));
    }
  }

  /** ImagePacker 编码后按序号写入沙箱 filesDir/codebook_gen/xxx_N.png */
  private async saveToSandbox(content: string, pixelMap: image.PixelMap): Promise<string> {
    try {
      const context = AppStorage.get<common.UIAbilityContext>('context');
      if (context === undefined) {
        return '';
      }
      const dirPath = context.filesDir + '/codebook_gen';
      if (!fileIo.accessSync(dirPath)) {
        fileIo.mkdirSync(dirPath);
      }
      const imagePacker = image.createImagePacker();
      const packOpts: image.PackingOption = { format: 'image/png', quality: 100 };
      const buffer = await imagePacker.packing(pixelMap, packOpts);
      const serial = Date.now();
      const safeName = this.safeFileName(content);
      const filePath = dirPath + '/' + safeName + '_' + serial.toString() + '.png';
      const file = await fileIo.open(filePath, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE);
      try {
        await fileIo.write(file.fd, buffer);
      } finally {
        await fileIo.close(file);
      }
      imagePacker.release();
      return filePath;
    } catch (err) {
      return '';
    }
  }

  private safeFileName(content: string): string {
    let name = content.substring(0, 16);
    let result = '';
    for (let i = 0; i < name.length; i++) {
      const ch = name.charAt(i);
      if (ch === '/' || ch === '\\' || ch === ':' || ch === '\n' || ch === ' ') {
        result += '_';
      } else {
        result += ch;
      }
    }
    if (result.length === 0) {
      result = 'code';
    }
    return result;
  }

  private async exportImages(): Promise<void> {
    if (this.batchPaths.length === 0) {
      return;
    }
    const fileNames: string[] = [];
    for (let i = 0; i < this.batchPaths.length; i++) {
      fileNames.push('code_' + (i + 1).toString() + '.png');
    }
    try {
      const ok = await ExportHelper.saveFiles(this.batchPaths, fileNames);
      this.statusMsg = ok ? this.getString($r('app.string.gen_export_ok')) :
        this.getString($r('app.string.gen_export_fail'));
    } catch (err) {
      this.statusMsg = this.getString($r('app.string.gen_export_fail'));
    }
  }

  private getString(res: Resource): string {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return '';
    }
    return context.resourceManager.getStringSync(res.id);
  }

  build() {
    Scroll(this.scroller) {
      Column() {
      // 类型选择（分段按钮）
      CapsuleSegmentButtonV2({
        items: this.typeItems,
        selectedIndex: this.activeTab,
        backgroundSystemMaterial: new uiMaterial.ImmersiveMaterial(),
        $selectedIndex: (index: number) => {
          this.activeTab = index;
          this.previewPixelMap = null;
          this.batchReady = false;
          this.batchSize = 0;
          this.statusMsg = '';
        }
      })
      .width('100%')
      .margin({ top: 12, bottom: 16 })

      Column() {
        if (this.activeTab === 0) {
          TextArea({ placeholder: this.getString($r('app.string.gen_input_hint')), text: this.textInput })
            .height(96)
            .onChange((value: string) => {
              this.textInput = value;
            })
        } else if (this.activeTab === 1) {
          TextInput({ placeholder: this.getString($r('app.string.gen_url_hint')), text: this.urlInput })
            .onChange((value: string) => {
              this.urlInput = value;
            })
        } else if (this.activeTab === 2) {
          TextInput({ placeholder: this.getString($r('app.string.gen_ssid')), text: this.ssid })
            .margin({ bottom: 8 })
            .onChange((value: string) => {
              this.ssid = value;
            })
          TextInput({ placeholder: this.getString($r('app.string.gen_wifi_pwd')), text: this.wifiPwd })
            .type(InputType.Password)
            .onChange((value: string) => {
              this.wifiPwd = value;
            })
        } else if (this.activeTab === 3) {
          TextInput({ placeholder: this.getString($r('app.string.gen_contact_name')), text: this.contactName })
            .margin({ bottom: 8 })
            .onChange((value: string) => {
              this.contactName = value;
            })
          TextInput({ placeholder: this.getString($r('app.string.gen_contact_tel')), text: this.contactTel })
            .margin({ bottom: 8 })
            .onChange((value: string) => {
              this.contactTel = value;
            })
          TextInput({ placeholder: this.getString($r('app.string.gen_contact_org')), text: this.contactOrg })
            .onChange((value: string) => {
              this.contactOrg = value;
            })
        } else {
          TextArea({ placeholder: this.getString($r('app.string.gen_input_hint')), text: this.vcardInput })
            .height(96)
            .onChange((value: string) => {
              this.vcardInput = value;
            })
        }
      }
      .width('100%')
      .padding({ left: 16, right: 16, bottom: 16 })

      Button(this.getString($r('app.string.gen_generate')))
        .width('92%')
        .alignSelf(ItemAlign.Center)
        .margin({ top: 16 })
        .backgroundColor($r('app.color.color_primary'))
        .fontColor('#FFFFFF')
        .onClick(() => {
          this.generatePreview();
        })

      if (this.statusMsg.length > 0) {
        Text(this.statusMsg)
          .fontSize(12)
          .fontColor($r('app.color.color_text_hint'))
          .margin({ top: 8 })
      }

      // 单张预览
      if (this.previewPixelMap !== null) {
        Column() {
          Text(this.getString($r('app.string.gen_preview')))
            .fontSize(12)
            .fontColor($r('app.color.color_text_hint'))
            .margin({ bottom: 8 })
          Image(this.previewPixelMap)
            .width(this.getQrSize() * 0.5)
            .height(this.getQrSize() * 0.5)
            .objectFit(ImageFit.Contain)
          Text(this.previewContent)
            .fontSize(11)
            .fontColor($r('app.color.color_text_hint'))
            .maxLines(2)
            .margin({ top: 8 })
        }
        .margin({ top: 16 })
      }

      // 批量结果 + 导出
      if (this.batchReady) {
        Column() {
          Text(this.batchSize.toString() + this.getString($r('app.string.gen_batch_count')))
            .fontSize(13)
            .fontColor($r('app.color.color_text_primary'))
            .margin({ bottom: 8 })
          Button(this.getString($r('app.string.gen_export')))
            .fontSize(13)
            .height(36)
            .backgroundColor($r('app.color.color_primary'))
            .fontColor('#FFFFFF')
            .borderRadius(18)
            .onClick(() => {
              this.exportImages();
            })
        }
        .margin({ top: 16 })
      }

      }
      .alignItems(HorizontalAlign.Start)
      .width('100%')
      .padding({ left: 16, right: 16, bottom: Constants.TAB_BAR_CLEARANCE_VP })
    }
    .scrollBar(BarState.Off)
    .width('100%')
    .height('100%')
    .padding({ top: this.topClearance() })
  }

  private tabName(index: number): string {
    if (index === 0) {
      return this.getString($r('app.string.gen_text'));
    }
    if (index === 1) {
      return this.getString($r('app.string.gen_url'));
    }
    if (index === 2) {
      return this.getString($r('app.string.gen_wifi'));
    }
    if (index === 3) {
      return this.getString($r('app.string.gen_contact'));
    }
    return this.getString($r('app.string.gen_vcard'));
  }
}
