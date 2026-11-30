/**
 * 扫码会话中"待入库"的条目：同一内容在会话内重复识别时数量累加。
 */
export class PendingCode {
  code: string = '';
  type: string = '';
  count: number = 0;

  constructor(code: string, type: string) {
    this.code = code;
    this.type = type;
    this.count = 1;
  }
}
