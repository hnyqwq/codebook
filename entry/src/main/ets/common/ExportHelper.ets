import { picker } from '@kit.CoreFileKit';
import { fileIo } from '@kit.CoreFileKit';
import { CodeRecord } from '../model/CodeRecord';

/**
 * 历史导出：DocumentViewPicker 选择目标文件 + fileIo 写入。
 */
export class ExportHelper {
  static async exportCsv(records: CodeRecord[]): Promise<boolean> {
    const text = ExportHelper.toCsv(records);
    return ExportHelper.saveText(text, ['codebook_history.csv']);
  }

  static async exportJson(records: CodeRecord[]): Promise<boolean> {
    const text = ExportHelper.toJson(records);
    return ExportHelper.saveText(text, ['codebook_history.json']);
  }

  static toCsv(records: CodeRecord[]): string {
    const lines: string[] = [];
    lines.push('code,type,tags,timestamp,note');
    for (const record of records) {
      lines.push(
        ExportHelper.csvField(record.code) + ',' +
        ExportHelper.csvField(record.type) + ',' +
        ExportHelper.csvField(record.tags) + ',' +
        record.timestamp.toString() + ',' +
        ExportHelper.csvField(record.note)
      );
    }
    return lines.join('\n');
  }

  static toJson(records: CodeRecord[]): string {
    const array: Array<Object> = [];
    for (const record of records) {
      const obj: Record<string, Object> = {
        'code': record.code as Object,
        'type': record.type as Object,
        'tags': record.tags as Object,
        'timestamp': record.timestamp as Object,
        'note': record.note as Object
      };
      array.push(obj);
    }
    return JSON.stringify(array, null, 2);
  }

  private static csvField(value: string): string {
    if (value.indexOf(',') >= 0 || value.indexOf('"') >= 0 || value.indexOf('\n') >= 0) {
      return '"' + value.replace(/"/g, '""') + '"';
    }
    return value;
  }

  static async saveText(text: string, fileNames: string[]): Promise<boolean> {
    const saveOptions = new picker.DocumentSaveOptions();
    saveOptions.newFileNames = fileNames;
    const viewPicker = new picker.DocumentViewPicker();
    const uris = await viewPicker.save(saveOptions);
    if (!uris || uris.length === 0) {
      return false;
    }
    const targetUri = uris[0];
    const file = await fileIo.open(targetUri, fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.TRUNC);
    try {
      await fileIo.write(file.fd, text);
    } finally {
      await fileIo.close(file);
    }
    return true;
  }

  /** 把沙箱内的一批文件导出为用户选择的多个文件 */
  static async saveFiles(localPaths: string[], fileNames: string[]): Promise<boolean> {
    if (localPaths.length === 0) {
      return false;
    }
    const saveOptions = new picker.DocumentSaveOptions();
    saveOptions.newFileNames = fileNames;
    const viewPicker = new picker.DocumentViewPicker();
    const uris = await viewPicker.save(saveOptions);
    if (!uris || uris.length === 0) {
      return false;
    }
    const count = Math.min(uris.length, localPaths.length);
    for (let i = 0; i < count; i++) {
      await fileIo.copy(localPaths[i], uris[i]);
    }
    return true;
  }
}
