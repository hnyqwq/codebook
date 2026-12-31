import { relationalStore } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import { CodeRecord } from '../model/CodeRecord';
import { DocItem } from '../model/DocItem';
import { AppSettings } from '../common/AppSettings';

/**
 * RelationalStore 数据层。
 * - codes 表：code, type, tags, timestamp, note（code 一律字符串存储，防止条码前导零丢失）
 * - docs 表：扫描件本地索引 name, uri, format, timestamp
 */
export class CodeDatabase {
  private static store: relationalStore.RdbStore | null = null;

  static async init(context: common.UIAbilityContext): Promise<void> {
    if (CodeDatabase.store !== null) {
      return;
    }
    const config: relationalStore.StoreConfig = {
      name: 'codebook.db',
      securityLevel: relationalStore.SecurityLevel.S1
    };
    const db = await relationalStore.getRdbStore(context, config);
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS codes (' +
      'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
      'code TEXT NOT NULL, ' +
      'type TEXT NOT NULL DEFAULT \'\', ' +
      'tags TEXT NOT NULL DEFAULT \'\', ' +
      'timestamp INTEGER NOT NULL DEFAULT 0, ' +
      'note TEXT NOT NULL DEFAULT \'\')'
    );
    await db.executeSql(
      'CREATE TABLE IF NOT EXISTS docs (' +
      'id INTEGER PRIMARY KEY AUTOINCREMENT, ' +
      'name TEXT NOT NULL, ' +
      'uri TEXT NOT NULL, ' +
      'format TEXT NOT NULL DEFAULT \'\', ' +
      'timestamp INTEGER NOT NULL DEFAULT 0)'
    );
    CodeDatabase.store = db;
    await CodeDatabase.applyRetention();
  }

  private static getStore(): relationalStore.RdbStore {
    const store = CodeDatabase.store;
    if (store === null) {
      throw new Error('CodeDatabase not initialized');
    }
    return store;
  }

  /** 按设置的保留时长清理过期历史（0 = 永久保留） */
  static async applyRetention(): Promise<void> {
    const days = AppSettings.getRetentionDays();
    if (days <= AppSettings.RETENTION_FOREVER) {
      return;
    }
    const cutoff = Date.now() - days * 24 * 60 * 60 * 1000;
    try {
      const store = CodeDatabase.getStore();
      const predicates = new relationalStore.RdbPredicates('codes');
      predicates.lessThan('timestamp', cutoff);
      await store.delete(predicates);
    } catch (err) {
      // 清理失败不阻塞初始化
    }
  }

  static async insertCode(record: CodeRecord): Promise<number> {
    const store = CodeDatabase.getStore();
    const bucket: relationalStore.ValuesBucket = {
      'code': record.code,
      'type': record.type,
      'tags': record.tags,
      'timestamp': record.timestamp,
      'note': record.note
    };
    return store.insert('codes', bucket);
  }

  /** 批量插入：单次事务完成，避免逐条 await 期间被高频扫码回调拖垮 UI */
  static async insertCodes(records: CodeRecord[]): Promise<number> {
    if (records.length === 0) {
      return 0;
    }
    const store = CodeDatabase.getStore();
    const buckets: relationalStore.ValuesBucket[] = [];
    for (let i = 0; i < records.length; i++) {
      buckets.push({
        'code': records[i].code,
        'type': records[i].type,
        'tags': records[i].tags,
        'timestamp': records[i].timestamp,
        'note': records[i].note
      });
    }
    return store.batchInsert('codes', buckets);
  }

  static async getAllCodes(): Promise<CodeRecord[]> {
    const store = CodeDatabase.getStore();
    const predicates = new relationalStore.RdbPredicates('codes');
    predicates.orderByDesc('timestamp');
    const resultSet = await store.query(predicates);
    const list: CodeRecord[] = [];
    try {
      while (resultSet.goToNextRow()) {
        list.push(CodeDatabase.rowToRecord(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return list;
  }

  /** 定向查询已存在的码：入库前去重用，避免整表加载 */
  static async getExistingCodes(codes: string[]): Promise<Set<string>> {
    const result: Set<string> = new Set<string>();
    if (codes.length === 0) {
      return result;
    }
    const store = CodeDatabase.getStore();
    const predicates = new relationalStore.RdbPredicates('codes');
    // 本 SDK 的 RdbPredicates 无 inString，用 or().equalTo 组合实现 IN 语义
    for (let i = 0; i < codes.length; i++) {
      if (i > 0) {
        predicates.or();
      }
      predicates.equalTo('code', codes[i]);
    }
    const resultSet = await store.query(predicates, ['code']);
    try {
      while (resultSet.goToNextRow()) {
        if (!resultSet.isColumnNull(resultSet.getColumnIndex('code'))) {
          result.add(resultSet.getString(resultSet.getColumnIndex('code')));
        }
      }
    } finally {
      resultSet.close();
    }
    return result;
  }

  static async searchCodes(keyword: string): Promise<CodeRecord[]> {
    const store = CodeDatabase.getStore();
    const predicates = new relationalStore.RdbPredicates('codes');
    if (keyword.length > 0) {
      predicates.like('code', '%' + keyword + '%')
        .or()
        .like('tags', '%' + keyword + '%')
        .or()
        .like('note', '%' + keyword + '%');
      predicates.orderByDesc('timestamp');
    } else {
      predicates.orderByDesc('timestamp');
    }
    const resultSet = await store.query(predicates);
    const list: CodeRecord[] = [];
    try {
      while (resultSet.goToNextRow()) {
        list.push(CodeDatabase.rowToRecord(resultSet));
      }
    } finally {
      resultSet.close();
    }
    return list;
  }

  static async updateCode(record: CodeRecord): Promise<void> {
    const store = CodeDatabase.getStore();
    const predicates = new relationalStore.RdbPredicates('codes');
    predicates.equalTo('id', record.id);
    const bucket: relationalStore.ValuesBucket = {
      'tags': record.tags,
      'note': record.note
    };
    await store.update(bucket, predicates);
  }

  static async deleteCode(id: number): Promise<void> {
    const store = CodeDatabase.getStore();
    const predicates = new relationalStore.RdbPredicates('codes');
    predicates.equalTo('id', id);
    await store.delete(predicates);
  }

  static async insertDoc(item: DocItem): Promise<number> {
    const store = CodeDatabase.getStore();
    const bucket: relationalStore.ValuesBucket = {
      'name': item.name,
      'uri': item.uri,
      'format': item.format,
      'timestamp': item.timestamp
    };
    return store.insert('docs', bucket);
  }

  static async getAllDocs(): Promise<DocItem[]> {
    const store = CodeDatabase.getStore();
    const predicates = new relationalStore.RdbPredicates('docs');
    predicates.orderByDesc('timestamp');
    const resultSet = await store.query(predicates);
    const list: DocItem[] = [];
    try {
      while (resultSet.goToNextRow()) {
        const item = new DocItem();
        item.id = resultSet.getLong(resultSet.getColumnIndex('id'));
        item.name = resultSet.getString(resultSet.getColumnIndex('name'));
        item.uri = resultSet.getString(resultSet.getColumnIndex('uri'));
        const fmt = resultSet.getColumnIndex('format');
        if (fmt >= 0 && !resultSet.isColumnNull(fmt)) {
          item.format = resultSet.getString(fmt);
        }
        item.timestamp = resultSet.getLong(resultSet.getColumnIndex('timestamp'));
        list.push(item);
      }
    } finally {
      resultSet.close();
    }
    return list;
  }

  static async deleteDoc(id: number): Promise<void> {
    const store = CodeDatabase.getStore();
    const predicates = new relationalStore.RdbPredicates('docs');
    predicates.equalTo('id', id);
    await store.delete(predicates);
  }

  private static rowToRecord(resultSet: relationalStore.ResultSet): CodeRecord {
    const codeIdx = resultSet.getColumnIndex('code');
    const idIdx = resultSet.getColumnIndex('id');
    const typeIdx = resultSet.getColumnIndex('type');
    const tagsIdx = resultSet.getColumnIndex('tags');
    const tsIdx = resultSet.getColumnIndex('timestamp');
    const noteIdx = resultSet.getColumnIndex('note');
    // 条码内容一律字符串读出，避免前导零丢失
    const code = resultSet.isColumnNull(codeIdx) ? '' : resultSet.getString(codeIdx);
    const type = resultSet.isColumnNull(typeIdx) ? '' : resultSet.getString(typeIdx);
    const tags = resultSet.isColumnNull(tagsIdx) ? '' : resultSet.getString(tagsIdx);
    const ts = resultSet.isColumnNull(tsIdx) ? 0 : resultSet.getLong(tsIdx);
    const note = resultSet.isColumnNull(noteIdx) ? '' : resultSet.getString(noteIdx);
    const record = new CodeRecord(code, type, tags, ts, note);
    record.id = resultSet.isColumnNull(idIdx) ? 0 : resultSet.getLong(idIdx);
    return record;
  }
}
