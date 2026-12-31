/**
 * 扫码会话中"待入库"的条目：同一内容会话内只保留一条，不做次数累加。
 */
export class PendingCode {
  code: string = '';
  type: string = '';

  constructor(code: string, type: string) {
    this.code = code;
    this.type = type;
  }
}
