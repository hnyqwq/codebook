/**
 * 码记录模型。注意：code 一律以字符串存储，防止条码（如 EAN-13）前导零丢失。
 */
export class CodeRecord {
  id: number = 0;
  code: string = '';
  type: string = '';
  tags: string = '';
  timestamp: number = 0;
  note: string = '';

  constructor(code: string, type: string, tags: string, timestamp: number, note: string) {
    this.code = code;
    this.type = type;
    this.tags = tags;
    this.timestamp = timestamp;
    this.note = note;
  }
}
