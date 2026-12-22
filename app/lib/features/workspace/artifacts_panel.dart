import 'package:material_ui/material_ui.dart';

import '../../domain/artifact_models.dart';

const kSupportedDocumentExtensions = <String>[
  'doc',
  'docx',
  'pdf',
  'json',
  'db',
  'sqlite',
  'sqlite3',
  'sql',
  'wsdl',
];

bool isSupportedArtifactPath(String path) {
  final normalized = path.trim().toLowerCase();
  final dotIndex = normalized.lastIndexOf('.');
  if (dotIndex < 0) return false;
  final extension = normalized.substring(dotIndex + 1);
  return kSupportedDocumentExtensions.contains(extension);
}

class ArtifactsPanel extends StatelessWidget {
  const ArtifactsPanel({
    super.key,
    required this.items,
    required this.isBusy,
    required this.onPickFiles,
    required this.onSubmitText,
    required this.onToggleEnabled,
    required this.onToggleVerified,
    required this.onDelete,
  });

  final List<ArtifactRecord> items;
  final bool isBusy;
  final VoidCallback onPickFiles;
  final Future<void> Function(String title, String text) onSubmitText;
  final ValueChanged<ArtifactRecord> onToggleEnabled;
  final ValueChanged<ArtifactRecord> onToggleVerified;
  final ValueChanged<ArtifactRecord> onDelete;

  Future<void> _openPasteDialog(BuildContext context) async {
    final titleCtrl = TextEditingController(text: 'заметка.md');
    final textCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Добавить текст в артефакты'),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                decoration: const InputDecoration(labelText: 'Название'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: textCtrl,
                maxLines: 8,
                decoration: const InputDecoration(
                  labelText: 'Содержимое для локальной модели',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Отмена'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Добавить'),
          ),
        ],
      ),
    );

    if (ok == true && textCtrl.text.trim().isNotEmpty) {
      await onSubmitText(titleCtrl.text, textCtrl.text);
    }
    titleCtrl.dispose();
    textCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final activeCount = items
        .where((e) => e.enabledForLlm && e.status == ArtifactStatus.indexed)
        .length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
          child: Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: isBusy ? null : onPickFiles,
                  icon: const Icon(Icons.upload_file, size: 18),
                  label: const Text('Файлы'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: isBusy ? null : () => _openPasteDialog(context),
                icon: const Icon(Icons.content_paste, size: 18),
                label: const Text('Текст'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
          child: Text(
            'В контексте LLM: $activeCount из ${items.length}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        const Divider(height: 1),
        Expanded(
          child: items.isEmpty
              ? const Center(
                  child: Padding(
                    padding: EdgeInsets.all(16),
                    child: Text(
                      'Добавьте файлы (.md, .txt, .json, .sql, .dart) или текст — локальная модель будет учитывать отмеченные источники.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: items.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final canEnable = item.status == ArtifactStatus.indexed;
                    return ListTile(
                      dense: true,
                      leading: Checkbox(
                        value: canEnable && item.enabledForLlm,
                        onChanged: canEnable
                            ? (_) => onToggleEnabled(item)
                            : null,
                      ),
                      title: Text(
                        item.fileName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        item.errorMessage ??
                            '${item.fileType.dbValue} · ${_fmtSize(item.fileSizeBytes)} · ${item.status.dbValue}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: item.verifiedByUser
                                ? 'Проверено пользователем'
                                : 'Отметить как проверенное',
                            icon: Icon(
                              item.verifiedByUser
                                  ? Icons.verified
                                  : Icons.verified_outlined,
                              size: 18,
                            ),
                            onPressed: () => onToggleVerified(item),
                          ),
                          IconButton(
                            tooltip: 'Удалить',
                            icon: const Icon(Icons.delete_outline, size: 18),
                            onPressed: () => onDelete(item),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  static String _fmtSize(int bytes) {
    if (bytes < 1024) return '$bytes Б';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} КБ';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} МБ';
  }
}
