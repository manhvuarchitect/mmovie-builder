import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/app_scope.dart';
import '../widgets/tv_focusable.dart';

class DiagnosticsScreen extends StatelessWidget {
  const DiagnosticsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final scope = AppScope.of(context);
    final logs = scope.playerLogs;
    final isTv = scope.isTvMode;
    final spacious = isTv || scope.isWideLayout(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Chẩn đoán'),
      ),
      body: logs == null
          ? const Center(
              child: Text(
                'Bộ nhớ log chưa được khởi tạo.',
                style: TextStyle(color: Colors.white60),
              ),
            )
          : AnimatedBuilder(
              animation: logs,
              builder: (context, _) {
                final entries = logs.entries;
                return Padding(
                  padding: EdgeInsets.symmetric(horizontal: spacious ? 28 : 16, vertical: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Hiển thị tối đa 50 dòng log [PlayerJS] gần nhất trong bộ nhớ (không lưu ra file, không chứa dữ liệu cá nhân).',
                        style: TextStyle(color: Colors.white60, fontSize: 13),
                      ),
                      ValueListenableBuilder<bool>(
                        valueListenable: logs.touchTraceEnabled,
                        builder: (context, enabled, _) => SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Ghi vết chạm'),
                          subtitle: const Text(
                            'Chỉ lưu trong RAM; tự tắt khi rời trình phát.',
                            style: TextStyle(color: Colors.white60, fontSize: 12),
                          ),
                          value: enabled,
                          onChanged: (value) => logs.touchTraceEnabled.value = value,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          TvFocusable(
                            autofocus: isTv,
                            onPressed: entries.isEmpty
                                ? null
                                : () async {
                                    await Clipboard.setData(
                                      ClipboardData(text: logs.asPlainText()),
                                    );
                                    if (!context.mounted) return;
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Đã sao chép log chẩn đoán'),
                                      ),
                                    );
                                  },
                            child: ElevatedButton.icon(
                              onPressed: entries.isEmpty
                                  ? null
                                  : () async {
                                      await Clipboard.setData(
                                        ClipboardData(text: logs.asPlainText()),
                                      );
                                      if (!context.mounted) return;
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text('Đã sao chép log chẩn đoán'),
                                        ),
                                      );
                                    },
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFFE50914),
                                foregroundColor: Colors.white,
                              ),
                              icon: const Icon(Icons.copy_rounded, size: 18),
                              label: Text('Sao chép (${entries.length})'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          TvFocusable(
                            onPressed: entries.isEmpty ? null : logs.clear,
                            child: OutlinedButton.icon(
                              onPressed: entries.isEmpty ? null : logs.clear,
                              icon: const Icon(Icons.delete_outline, size: 18),
                              label: const Text('Xóa'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Expanded(
                        child: Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: const Color(0xFF141824),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: Colors.white12),
                          ),
                          child: entries.isEmpty
                              ? const Center(
                                  child: Text(
                                    'Chưa có log [PlayerJS] nào.\nHãy mở phát một bộ phim rồi quay lại đây.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(color: Colors.white54),
                                  ),
                                )
                              : ListView.builder(
                                  itemCount: entries.length,
                                  itemBuilder: (context, idx) {
                                    // Show newest entries first for easy reading.
                                    final line = entries[entries.length - 1 - idx];
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 4),
                                      child: SelectableText(
                                        line,
                                        style: const TextStyle(
                                          color: Colors.white70,
                                          fontFamily: 'monospace',
                                          fontSize: 12,
                                          height: 1.35,
                                        ),
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
    );
  }
}
