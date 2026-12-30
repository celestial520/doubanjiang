import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/app_logger.dart';
import '../../core/theme.dart';

class LogsPage extends StatefulWidget {
  const LogsPage({super.key});

  @override
  State<LogsPage> createState() => _LogsPageState();
}

class _LogsPageState extends State<LogsPage> {
  AppLogLevel? _filter;

  @override
  void initState() {
    super.initState();
    AppLogger.instance.addListener(_onLogsChanged);
  }

  @override
  void dispose() {
    AppLogger.instance.removeListener(_onLogsChanged);
    super.dispose();
  }

  void _onLogsChanged() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final all = AppLogger.instance.entries.reversed.toList();
    final filtered = _filter == null
        ? all
        : all.where((e) => e.level == _filter).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '运行日志',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: '复制全部日志',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () {
              final text = AppLogger.instance.formatAll(header: '豆瓣酱诊断日志');
              Clipboard.setData(ClipboardData(text: text));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('已复制脱敏运行日志')),
              );
            },
          ),
          IconButton(
            tooltip: '清空日志',
            icon: const Icon(Icons.delete_outline_rounded),
            onPressed: AppLogger.instance.clear,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
            child: Row(
              children: [
                for (final item in const <(AppLogLevel?, String)>[
                  (null, '全部'),
                  (AppLogLevel.info, 'INFO'),
                  (AppLogLevel.warn, 'WARN'),
                  (AppLogLevel.error, 'ERROR'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(item.$2),
                      selected: _filter == item.$1,
                      showCheckmark: false,
                      side: BorderSide.none,
                      selectedColor: DoubanColors.green.withValues(alpha: 0.16),
                      onSelected: (_) => setState(() => _filter = item.$1),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      '暂无日志记录',
                      style: TextStyle(color: Colors.grey.shade500),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final e = filtered[i];
                      final color = switch (e.level) {
                        AppLogLevel.info => DoubanColors.green,
                        AppLogLevel.warn => Colors.orange,
                        AppLogLevel.error => Colors.redAccent,
                      };
                      return Padding(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Text(
                                  e.level.label,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: color,
                                  ),
                                ),
                                const SizedBox(width: 6),
                                Text(
                                  '[${e.tag}]',
                                  style: const TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  '${e.timestamp.hour.toString().padLeft(2, '0')}:${e.timestamp.minute.toString().padLeft(2, '0')}:${e.timestamp.second.toString().padLeft(2, '0')}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: Colors.grey.shade500,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 3),
                            SelectableText(
                              e.message,
                              style: const TextStyle(fontSize: 13),
                            ),
                            if (e.detail != null && e.detail!.isNotEmpty) ...[
                              const SizedBox(height: 3),
                              SelectableText(
                                e.detail!,
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: Colors.grey.shade500,
                                ),
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
