import 'dart:io';

import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqflite/sqflite.dart';

class DatabaseService {
  static const String _dbName = 'random.db';
  late Database _db;

  Future<void> initialize() async {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }

    final dbPath = await getApplicationDocumentsDirectory();
    final path = join(dbPath.path, 'dev', 'Random', _dbName);

    // Ensure directory exists
    await Directory(dirname(path)).create(recursive: true);

    _db = await openDatabase(
      path,
      version: 1,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE list_groups (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            name TEXT NOT NULL,
            sort_order INTEGER DEFAULT 0
          )
        ''');

        await db.execute('''
          CREATE TABLE list_items (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            group_id INTEGER NOT NULL,
            content TEXT NOT NULL,
            sort_order INTEGER DEFAULT 0,
            FOREIGN KEY (group_id) REFERENCES list_groups(id) ON DELETE CASCADE
          )
        ''');

        await db.execute('''
          CREATE TABLE logs (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            timestamp TEXT NOT NULL,
            mode TEXT NOT NULL,
            group_id INTEGER,
            item_id INTEGER,
            result_number INTEGER,
            FOREIGN KEY (group_id) REFERENCES list_groups(id),
            FOREIGN KEY (item_id) REFERENCES list_items(id)
          )
        ''');
      },
    );
  }

  // ==================== Group Operations ====================

  Future<List<Map<String, dynamic>>> getGroups() async {
    return await _db.query('list_groups', orderBy: 'sort_order, id');
  }

  Future<int> addGroup(String name) async {
    final result = await _db.rawQuery(
      'SELECT COALESCE(MAX(sort_order), 0) + 1 as next_order FROM list_groups',
    );
    final nextOrder = result.first['next_order'] as int;

    return await _db.insert('list_groups', {
      'name': name,
      'sort_order': nextOrder,
    });
  }

  Future<void> updateGroup(int id, String name) async {
    await _db.update(
      'list_groups',
      {'name': name},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteGroup(int id) async {
    await _db.delete('list_groups', where: 'id = ?', whereArgs: [id]);
  }

  // ==================== Item Operations ====================

  Future<List<Map<String, dynamic>>> getItems(int groupId) async {
    return await _db.query(
      'list_items',
      where: 'group_id = ?',
      whereArgs: [groupId],
      orderBy: 'sort_order, id',
    );
  }

  Future<int> addItem(int groupId, String content) async {
    final result = await _db.rawQuery(
      'SELECT COALESCE(MAX(sort_order), 0) + 1 as next_order FROM list_items WHERE group_id = ?',
      [groupId],
    );
    final nextOrder = result.first['next_order'] as int;

    return await _db.insert('list_items', {
      'group_id': groupId,
      'content': content,
      'sort_order': nextOrder,
    });
  }

  Future<void> addItems(int groupId, List<String> contents) async {
    final result = await _db.rawQuery(
      'SELECT COALESCE(MAX(sort_order), 0) + 1 as next_order FROM list_items WHERE group_id = ?',
      [groupId],
    );
    int nextOrder = result.first['next_order'] as int;

    final batch = _db.batch();
    for (final content in contents) {
      batch.insert('list_items', {
        'group_id': groupId,
        'content': content,
        'sort_order': nextOrder++,
      });
    }
    await batch.commit();
  }

  Future<void> updateItem(int id, String content) async {
    await _db.update(
      'list_items',
      {'content': content},
      where: 'id = ?',
      whereArgs: [id],
    );
  }

  Future<void> deleteItem(int id) async {
    await _db.delete('list_items', where: 'id = ?', whereArgs: [id]);
  }

  // ==================== Log Operations ====================

  Future<List<Map<String, dynamic>>> getLogs({
    int limit = 50,
    int offset = 0,
  }) async {
    return await _db.rawQuery(
      '''
      SELECT 
        l.id, l.timestamp, l.mode, l.result_number,
        l.group_id, l.item_id,
        g.name as group_name,
        i.content as item_content
      FROM logs l
      LEFT JOIN list_groups g ON l.group_id = g.id
      LEFT JOIN list_items i ON l.item_id = i.id
      ORDER BY l.id DESC
      LIMIT ? OFFSET ?
    ''',
      [limit, offset],
    );
  }

  Future<int> getLogCount() async {
    final result = await _db.rawQuery('SELECT COUNT(*) as count FROM logs');
    return Sqflite.firstIntValue(result) ?? 0;
  }

  Future<void> addLog({
    String mode = 'listmode',
    int? groupId,
    int? itemId,
    int? resultNumber,
  }) async {
    await _db.insert('logs', {
      'timestamp': DateTime.now().toIso8601String(),
      'mode': mode,
      'group_id': groupId,
      'item_id': itemId,
      'result_number': resultNumber,
    });
  }

  Future<void> clearLogs() async {
    await _db.delete('logs');
  }

  Future<void> deleteLog(int id) async {
    await _db.delete('logs', where: 'id = ?', whereArgs: [id]);
  }

  // ==================== Stats Operations ====================

  Future<Map<String, int>> getModeCounts() async {
    final result = await _db.rawQuery('''
      SELECT mode, COUNT(*) as count 
      FROM logs 
      GROUP BY mode
    ''');

    final Map<String, int> counts = {};
    for (final row in result) {
      counts[row['mode'] as String] = row['count'] as int;
    }
    return counts;
  }

  Future<List<Map<String, dynamic>>> getGroupDrawCounts() async {
    return await _db.rawQuery('''
      SELECT g.name, COUNT(l.id) as count
      FROM logs l
      JOIN list_groups g ON l.group_id = g.id
      WHERE l.mode = 'listmode'
      GROUP BY g.id
      ORDER BY count DESC
    ''');
  }

  Future<List<Map<String, dynamic>>> getDailyDrawCounts(int days) async {
    // SQLite doesn't have a sophisticated date function like MySQL/PG,
    // so we process some of this string manipulation carefully.
    // Assuming timestamp is ISO8601 format (YYYY-MM-DDTHH:MM:SS...)
    // We want to group by the date part (first 10 chars).

    return await _db.rawQuery('''
      SELECT substr(timestamp, 1, 10) as date, COUNT(*) as count
      FROM logs
      WHERE date(timestamp) >= date('now', '-$days days')
      GROUP BY date
      ORDER BY date ASC
    ''');
  }
}
