import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/database_service.dart';

/// 抽取日志页面
class LogPage extends StatefulWidget {
  final DatabaseService db;
  const LogPage({super.key, required this.db});

  @override
  State<LogPage> createState() => _LogPageState();
}

class _LogPageState extends State<LogPage> {
  List<Map<String, dynamic>> _logs = [];
  bool _isLoading = true;
  int _totalCount = 0;
  static const int _pageSize = 50;
  int _currentPage = 0;

  @override
  void initState() {
    super.initState();
    _loadLogs();
  }

  Future<void> _loadLogs() async {
    setState(() => _isLoading = true);
    final count = await widget.db.getLogCount();
    final logs = await widget.db.getLogs(
      limit: _pageSize,
      offset: _currentPage * _pageSize,
    );
    setState(() {
      _totalCount = count;
      _logs = logs;
      _isLoading = false;
    });
  }

  Future<void> _clearAllLogs() async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.delete_sweep_rounded, color: Colors.red),
        title: const Text('清空日志'),
        content: const Text('确定要清空所有抽取日志吗？此操作不可撤销。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            child: const Text('清空'),
          ),
        ],
      ),
    );
    if (confirm == true) {
      await widget.db.clearLogs();
      _currentPage = 0;
      await _loadLogs();
    }
  }

  String _formatTimestamp(String? timestamp) {
    if (timestamp == null) return '未知时间';
    try {
      final dt = DateTime.parse(timestamp);
      return DateFormat('yyyy-MM-dd HH:mm:ss').format(dt);
    } catch (_) {
      return timestamp;
    }
  }

  String _formatResult(Map<String, dynamic> log) {
    final mode = log['mode'] as String;
    if (mode == 'nummode') {
      return '${log['result_number'] ?? '?'}';
    } else {
      final content = log['item_content'] as String?;
      return content ?? '(已删除)';
    }
  }

  String _formatMode(String mode) {
    return mode == 'nummode' ? '数字模式' : '列表模式';
  }

  IconData _modeIcon(String mode) {
    return mode == 'nummode' ? Icons.tag_rounded : Icons.list_alt_rounded;
  }

  int get _totalPages => (_totalCount / _pageSize).ceil().clamp(1, 9999);

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;

    return Column(
      children: [
        // 顶部标题栏
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 12, 8),
          child: Row(
            children: [
              Icon(Icons.history_rounded, color: colorScheme.primary),
              const SizedBox(width: 8),
              Text(
                '抽取日志',
                style: Theme.of(
                  context,
                ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 3,
                ),
                decoration: BoxDecoration(
                  color: colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '共 $_totalCount 条',
                  style: TextStyle(
                    fontSize: 12,
                    color: colorScheme.onPrimaryContainer,
                  ),
                ),
              ),
              const Spacer(),
              IconButton(
                onPressed: _loadLogs,
                icon: const Icon(Icons.refresh_rounded),
                tooltip: '刷新',
              ),
              const SizedBox(width: 4),
              if (_totalCount > 0)
                IconButton(
                  onPressed: _clearAllLogs,
                  icon: const Icon(Icons.delete_sweep_rounded),
                  tooltip: '清空日志',
                  color: Colors.red.shade300,
                ),
            ],
          ),
        ),
        const Divider(height: 1),
        // 日志列表
        Expanded(
          child: _isLoading
              ? const Center(child: CircularProgressIndicator())
              : _logs.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.receipt_long_rounded,
                        size: 64,
                        color: colorScheme.outline.withValues(alpha: 0.5),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        '暂无日志记录',
                        style: TextStyle(color: colorScheme.outline),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(8),
                  itemCount: _logs.length,
                  itemBuilder: (ctx, i) {
                    final log = _logs[i];
                    final mode = log['mode'] as String;
                    final groupName = log['group_name'] as String?;

                    return Card(
                      elevation: 0,
                      color: colorScheme.surfaceContainerLow,
                      margin: const EdgeInsets.symmetric(
                        vertical: 2,
                        horizontal: 4,
                      ),
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: mode == 'nummode'
                              ? colorScheme.tertiaryContainer
                              : colorScheme.primaryContainer,
                          child: Icon(
                            _modeIcon(mode),
                            size: 20,
                            color: mode == 'nummode'
                                ? colorScheme.onTertiaryContainer
                                : colorScheme.onPrimaryContainer,
                          ),
                        ),
                        title: Text(
                          _formatResult(log),
                          style: const TextStyle(fontWeight: FontWeight.w500),
                        ),
                        subtitle: Text(
                          '${_formatMode(mode)}'
                          '${groupName != null ? ' · $groupName' : ''}'
                          ' · ${_formatTimestamp(log['timestamp'] as String?)}',
                          style: TextStyle(
                            fontSize: 12,
                            color: colorScheme.outline,
                          ),
                        ),
                        trailing: IconButton(
                          icon: const Icon(Icons.delete_outline_rounded),
                          iconSize: 18,
                          color: colorScheme.outline,
                          onPressed: () async {
                            await widget.db.deleteLog(log['id'] as int);
                            await _loadLogs();
                          },
                        ),
                      ),
                    );
                  },
                ),
        ),
        // 分页栏
        if (_totalPages > 1)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 8),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: colorScheme.outlineVariant),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  onPressed: _currentPage > 0
                      ? () {
                          _currentPage--;
                          _loadLogs();
                        }
                      : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                const SizedBox(width: 8),
                Text(
                  '第 ${_currentPage + 1} / $_totalPages 页',
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(width: 8),
                IconButton(
                  onPressed: _currentPage < _totalPages - 1
                      ? () {
                          _currentPage++;
                          _loadLogs();
                        }
                      : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
