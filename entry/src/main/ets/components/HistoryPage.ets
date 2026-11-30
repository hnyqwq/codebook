import { common } from '@kit.AbilityKit';
import { CapsuleSegmentButtonV2, SegmentButtonV2Items, uiMaterial } from '@kit.ArkUI';
import { pasteboard } from '@kit.BasicServicesKit';
import { CodeRecord } from '../model/CodeRecord';
import { CodeDatabase } from '../db/CodeDatabase';
import { AppSettings } from '../common/AppSettings';
import { ExportHelper } from '../common/ExportHelper';
import { Constants } from '../common/Constants';

/**
 * 历史页：扫码历史 + 标签 + 搜索 + 详情编辑 + CSV/JSON 导出。
 */
@Component
export struct HistoryPage {
  @State records: CodeRecord[] = [];
  @State keyword: string = '';
  @State editing: CodeRecord | null = null;
  @State editTags: string = '';
  @State editNote: string = '';
  @StorageProp('topRectHeightPx') topRectPx: number = 0;
  @StorageProp('currentTabIndex') @Watch('onTabChanged') currentTabIndex: number = -1;
  scroller: Scroller = new Scroller();
  @State exportMode: number = 0;
  private exportItems: SegmentButtonV2Items = new SegmentButtonV2Items([
    { text: $r('app.string.hist_export_csv') },
    { text: $r('app.string.hist_export_json') }
  ]);

  aboutToAppear(): void {
    this.reload();
  }

  onTabChanged(index: number): void {
    // @Watch 仅在值变化时触发（创建时不触发），切回历史 Tab（index 2）时刷新列表
    if (index === 2) {
      this.reload();
    }
  }

  reload(): void {
    CodeDatabase.searchCodes(this.keyword).then((list: CodeRecord[]) => {
      this.records = list;
    }).catch(() => {
      this.records = [];
    });
  }

  private formatTime(ts: number): string {
    const date = new Date(ts);
    const pad = (n: number): string => {
      return n < 10 ? '0' + n.toString() : n.toString();
    };
    return date.getFullYear().toString() + '-' + pad(date.getMonth() + 1) + '-' + pad(date.getDate()) +
      ' ' + pad(date.getHours()) + ':' + pad(date.getMinutes()) + ':' + pad(date.getSeconds());
  }

  private copyCode(record: CodeRecord): void {
    try {
      const pasteData = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, record.code);
      const systemPasteboard = pasteboard.getSystemPasteboard();
      systemPasteboard.setPasteData(pasteData);
      this.showToast($r('app.string.hist_copied'));
    } catch (err) {
      // 复制失败忽略
    }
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

  private async exportAs(json: boolean): Promise<void> {
    if (this.records.length === 0) {
      this.showToast($r('app.string.hist_export_empty'));
      return;
    }
    try {
      let ok = false;
      if (json) {
        ok = await ExportHelper.exportJson(this.records);
      } else {
        ok = await ExportHelper.exportCsv(this.records);
      }
      if (!ok) {
        this.showToast($r('app.string.hist_export_fail'));
      }
    } catch (err) {
      this.showToast($r('app.string.hist_export_fail'));
    }
  }

  private async saveEdit(): Promise<void> {
    const record = this.editing;
    if (record === null) {
      return;
    }
    try {
      record.tags = this.editTags;
      record.note = this.editNote;
      await CodeDatabase.updateCode(record);
      this.editing = null;
      this.reload();
    } catch (err) {
      // ignore
    }
  }

  private async deleteRecord(record: CodeRecord): Promise<void> {
    try {
      await CodeDatabase.deleteCode(record.id);
      this.showToast($r('app.string.hist_deleted'));
      this.editing = null;
      this.reload();
    } catch (err) {
      // ignore
    }
  }

  build() {
    Stack() {
      Column() {
        // 搜索栏
        TextInput({ placeholder: this.getStringRes($r('app.string.hist_search_hint')) })
          .width('92%')
          .height(40)
          .fontSize(14)
          .borderRadius(20)
          .backgroundColor($r('app.color.color_card'))
          .margin({ top: 8, bottom: 8 })
          .onChange((value: string) => {
            this.keyword = value;
            this.reload();
          })

        // 导出（分段按钮：CSV / JSON）
        CapsuleSegmentButtonV2({
          items: this.exportItems,
          selectedIndex: this.exportMode,
          backgroundSystemMaterial: new uiMaterial.ImmersiveMaterial(),
          $selectedIndex: (index: number) => {
            this.exportMode = index;
            this.exportAs(index === 1);
          }
        })
        .width('92%')
        .margin({ bottom: 8 })

        if (this.records.length === 0) {
          Column() {
            Text(this.getStringRes($r('app.string.hist_empty')))
              .fontSize(14)
              .fontColor($r('app.color.color_text_hint'))
          }
          .width('100%')
          .layoutWeight(1)
          .justifyContent(FlexAlign.Center)
        } else {
          List({ scroller: this.scroller }) {
            ForEach(this.records, (record: CodeRecord) => {
              ListItem() {
                Column() {
                  Row() {
                    Text(record.code)
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor($r('app.color.color_text_primary'))
                      .maxLines(2)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                      .layoutWeight(1)
                    Text(record.type)
                      .fontSize(11)
                      .fontColor($r('app.color.color_primary'))
                      .margin({ left: 8 })
                  }
                  .width('100%')

                  Row() {
                    Text(this.formatTime(record.timestamp))
                      .fontSize(11)
                      .fontColor($r('app.color.color_text_hint'))
                      .layoutWeight(1)
                    if (record.tags.length > 0) {
                      Text(record.tags)
                        .fontSize(11)
                        .fontColor($r('app.color.color_success'))
                        .maxLines(1)
                        .textOverflow({ overflow: TextOverflow.Ellipsis })
                        .margin({ left: 8 })
                    }
                  }
                  .width('100%')
                  .margin({ top: 4 })
                }
                .alignItems(HorizontalAlign.Start)
                .width('100%')
                .padding(12)
                .borderRadius(12)
                .backgroundColor($r('app.color.color_card'))
                .margin({ bottom: 8 })
                .onClick(() => {
                  this.editing = record;
                  this.editTags = record.tags;
                  this.editNote = record.note;
                })
                .bindContextMenu(this.recordMenu(record), ResponseType.LongPress)
              }
            }, (record: CodeRecord) => record.id.toString() + '_' + record.timestamp.toString())
          }
          .width('92%')
          .layoutWeight(1)
          .scrollBar(BarState.Auto)
        }
      }
      .width('100%')
      .height('100%')
      .padding({ top: px2vp(this.topRectPx) + Constants.TITLE_BAR_CLEARANCE_VP,
        bottom: Constants.TAB_BAR_CLEARANCE_VP })

      if (this.editing !== null) {
        // 详情半模态（自绘）
        Column() {
          Blank()
          Column() {
            Text(this.getStringRes($r('app.string.hist_detail')))
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor($r('app.color.color_text_primary'))
              .margin({ bottom: 12 })

            Text(this.editing.code)
              .fontSize(14)
              .fontColor($r('app.color.color_text_primary'))
              .width('100%')
              .padding(10)
              .borderRadius(8)
              .backgroundColor($r('app.color.color_tag_bg'))
              .copyOption(CopyOptions.InApp)
              .margin({ bottom: 8 })

            Text(this.getStringRes($r('app.string.hist_type')) + ': ' + this.editing.type +
              '  ' + this.getStringRes($r('app.string.hist_time')) + ': ' +
              this.formatTime(this.editing.timestamp))
              .fontSize(12)
              .fontColor($r('app.color.color_text_hint'))
              .margin({ bottom: 12 })

            TextInput({ placeholder: this.getStringRes($r('app.string.hist_tags_hint')), text: this.editTags })
              .fontSize(13)
              .height(40)
              .margin({ bottom: 8 })
              .onChange((value: string) => {
                this.editTags = value;
              })

            TextInput({ placeholder: this.getStringRes($r('app.string.hist_note_hint')), text: this.editNote })
              .fontSize(13)
              .height(40)
              .margin({ bottom: 12 })
              .onChange((value: string) => {
                this.editNote = value;
              })

            Row() {
              Button(this.getStringRes($r('app.string.hist_delete')))
                .fontSize(13)
                .backgroundColor($r('app.color.color_danger'))
                .fontColor('#FFFFFF')
                .layoutWeight(1)
                .margin({ right: 8 })
                .onClick(() => {
                  this.deleteRecord(this.editing!);
                })
              Button(this.getStringRes($r('app.string.hist_save_tags')))
                .fontSize(13)
                .backgroundColor($r('app.color.color_primary'))
                .fontColor('#FFFFFF')
                .layoutWeight(1)
                .onClick(() => {
                  this.saveEdit();
                })
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .borderRadius({ topLeft: 20, topRight: 20 })
          .backgroundColor($r('app.color.color_card'))
          .onClick(() => {
            // 点击面板内容不关闭弹层（事件在子组件消费，不会冒泡到遮罩）
          })
        }
        .width('100%')
        .height('100%')
        .onClick((event: ClickEvent) => {
          // 点击遮罩关闭
          if (event !== null) {
            this.editing = null;
          }
        })
      }
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  recordMenu(record: CodeRecord) {
    Menu() {
      MenuItem({ content: this.getStringRes($r('app.string.hist_copy')) }).onClick(() => {
        this.copyCode(record);
      })
      MenuItem({ content: this.getStringRes($r('app.string.hist_delete')) }).onClick(() => {
        this.deleteRecord(record);
      })
    }
  }

  private getStringRes(res: Resource): string {
    const context = AppStorage.get<common.UIAbilityContext>('context');
    if (context === undefined) {
      return '';
    }
    return context.resourceManager.getStringSync(res.id);
  }
}
