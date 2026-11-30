import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { DocType, DocumentScanner, DocumentScannerConfig, FilterId, SaveOption, ShootingMode } from '@kit.VisionKit';
import { DocItem } from '../model/DocItem';
import { CodeDatabase } from '../db/CodeDatabase';
import { AppSettings } from '../common/AppSettings';
import { Constants } from '../common/Constants';

/**
 * 文档页：Vision Kit DocumentScanner 组件扫描，onResult 返回 JPG/PDF/EXCEL 文件 URI 列表；
 * 扫描后按"日期_类型_序号"自动命名（fileIo 拷贝到沙箱）并写入本地索引。
 */
@Component
export struct DocPage {
  @State docItems: DocItem[] = [];
  @State statusMsg: string = '';
  @State showScanner: boolean = false;
  @StorageProp('topRectHeightPx') topRectPx: number = 0;
  scroller: Scroller = new Scroller();
  private docScanConfig: DocumentScannerConfig = new DocumentScannerConfig();

  aboutToAppear(): void {
    try {
      this.docScanConfig.supportType = [DocType.DOC, DocType.SHEET];
      this.docScanConfig.isGallerySupported = true;
      this.docScanConfig.editTabs = [];
      this.docScanConfig.maxShotCount = 20;
      this.docScanConfig.defaultFilterId = FilterId.ORIGINAL;
      this.docScanConfig.defaultShootingMode = ShootingMode.MANUAL;
      this.docScanConfig.isShareable = true;
      this.docScanConfig.originalUris = [];
    } catch (err) {
      // 配置失败使用默认值
    }
    this.reload();
  }

  private reload(): void {
    CodeDatabase.getAllDocs().then((list: DocItem[]) => {
      this.docItems = list;
    }).catch(() => {
      this.docItems = [];
    });
  }

  private formatExt(saveType: SaveOption): string {
    if (saveType === SaveOption.PDF) {
      return 'pdf';
    }
    if (saveType === SaveOption.EXCEL) {
      return 'xlsx';
    }
    return 'jpg';
  }

  private formatLabel(saveType: SaveOption): string {
    if (saveType === SaveOption.PDF) {
      return this.getString($r('app.string.doc_type_pdf'));
    }
    if (saveType === SaveOption.EXCEL) {
      return this.getString($r('app.string.doc_type_excel'));
    }
    return this.getString($r('app.string.doc_type_jpg'));
  }

  private handleResult(code: number, saveType: SaveOption, uris: string[]): void {
    if (code === -1) {
      // 用户主动取消扫描：静默返回入口卡片
      this.showScanner = false;
      return;
    }
    if (code !== 200 || !uris || uris.length === 0) {
      this.statusMsg = this.getString($r('app.string.doc_no_result'));
      this.showScanner = false;
      return;
    }
    this.importDocs(uris, this.formatExt(saveType), this.formatLabel(saveType))
      .catch(() => {
        this.statusMsg = this.getString($r('app.string.doc_save_fail'));
      })
      .finally(() => {
        this.showScanner = false;
      });
  }

  /** 按"日期_类型_序号"命名并拷入沙箱 */
  private async importDocs(uris: string[], ext: string, label: string): Promise<void> {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return;
    }
    const dirPath = context.filesDir + '/codebook_docs';
    if (!fileIo.accessSync(dirPath)) {
      fileIo.mkdirSync(dirPath);
    }
    const dateStr = DocPage.dateString(Date.now());
    const typeName = ext.toUpperCase();
    let seqNo = 0;
    for (let i = 0; i < uris.length; i++) {
      // 同一天同类型重名时递增序号（001→002…），避免 copy 覆盖旧文件
      let name = '';
      let destPath = '';
      do {
        seqNo++;
        const seq = seqNo.toString().padStart(3, '0');
        name = dateStr + '_' + typeName + '_' + seq + '.' + ext;
        destPath = dirPath + '/' + name;
      } while (fileIo.accessSync(destPath));
      try {
        await fileIo.copy(uris[i], destPath);
        const item = new DocItem();
        item.name = name;
        item.uri = destPath;
        item.format = label;
        item.timestamp = Date.now();
        await CodeDatabase.insertDoc(item);
        this.statusMsg = this.getString($r('app.string.doc_saved')) + ': ' + name;
      } catch (err) {
        this.statusMsg = this.getString($r('app.string.doc_save_fail'));
      }
    }
    this.reload();
  }

  private static dateString(ts: number): string {
    const d = new Date(ts);
    const pad = (n: number): string => {
      return n < 10 ? '0' + n.toString() : n.toString();
    };
    return d.getFullYear().toString() + pad(d.getMonth() + 1) + pad(d.getDate());
  }

  private formatTime(ts: number): string {
    const d = new Date(ts);
    const pad = (n: number): string => {
      return n < 10 ? '0' + n.toString() : n.toString();
    };
    return d.getFullYear().toString() + '-' + pad(d.getMonth() + 1) + '-' + pad(d.getDate()) +
      ' ' + pad(d.getHours()) + ':' + pad(d.getMinutes());
  }

  private async deleteDoc(item: DocItem): Promise<void> {
    try {
      await CodeDatabase.deleteDoc(item.id);
      try {
        await fileIo.unlink(item.uri);
      } catch (err) {
        // 文件可能已被外部删除
      }
      this.reload();
    } catch (err) {
      // ignore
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
    Column() {
      // 扫描区：默认入口卡片，点击"开始扫描"后挂载 DocumentScanner；结束后回到卡片，可重复调起
      if (this.showScanner) {
        DocumentScanner({
          scannerConfig: this.docScanConfig,
          onResult: (code: number, saveType: SaveOption, uris: string[]) => {
            this.handleResult(code, saveType, uris);
          }
        })
          .width('100%')
          .height(320)
          .margin({ top: 8 })
      } else {
        Column() {
          SymbolGlyph($r('sys.symbol.doc_text'))
            .fontSize(56)
            .fontColor([$r('app.color.color_primary')])
            .margin({ bottom: 12 })
          Button(this.getString($r('app.string.doc_scan_start')))
            .fontSize(15)
            .height(40)
            .padding({ left: 32, right: 32 })
            .backgroundColor($r('app.color.color_primary'))
            .fontColor('#FFFFFF')
            .onClick(() => {
              this.showScanner = true;
            })
          Text(this.getString($r('app.string.doc_scan_desc')))
            .fontSize(12)
            .fontColor($r('app.color.color_text_hint'))
            .textAlign(TextAlign.Center)
            .margin({ top: 12, left: 24, right: 24 })
        }
        .width('100%')
        .height(320)
        .margin({ top: 8 })
        .justifyContent(FlexAlign.Center)
        .borderRadius(16)
        .backgroundColor($r('app.color.color_card'))
      }

      if (this.statusMsg.length > 0) {
        Text(this.statusMsg)
          .fontSize(12)
          .fontColor($r('app.color.color_text_hint'))
          .margin({ top: 6, left: 16, right: 16 })
      }

      Text(this.getString($r('app.string.doc_local_title')) + ' (' + this.docItems.length.toString() + ')')
        .fontSize(14)
        .fontWeight(FontWeight.Bold)
        .fontColor($r('app.color.color_text_primary'))
        .width('92%')
        .margin({ top: 12, bottom: 4 })

      if (this.docItems.length === 0) {
        Text(this.getString($r('app.string.doc_empty')))
          .fontSize(12)
          .fontColor($r('app.color.color_text_hint'))
          .padding(16)
      } else {
        List({ scroller: this.scroller }) {
          ForEach(this.docItems, (item: DocItem) => {
            ListItem() {
              Row() {
                Column() {
                  Text(item.name)
                    .fontSize(13)
                    .fontColor($r('app.color.color_text_primary'))
                    .maxLines(1)
                    .textOverflow({ overflow: TextOverflow.Ellipsis })
                  Text(this.formatTime(item.timestamp) + '  ' + item.format)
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
                    this.deleteDoc(item);
                  })
              }
              .width('100%')
              .padding(10)
              .borderRadius(10)
              .backgroundColor($r('app.color.color_card'))
              .margin({ bottom: 6 })
            }
          }, (item: DocItem) => item.id.toString() + '_' + item.name)
        }
        .width('92%')
        .layoutWeight(1)
        .scrollBar(BarState.Auto)
        .margin({ top: 4 })
      }
    }
    .width('100%')
    .height('100%')
    .padding({ top: px2vp(this.topRectPx) + Constants.TITLE_BAR_CLEARANCE_VP,
      bottom: Constants.TAB_BAR_CLEARANCE_VP })
  }
}
