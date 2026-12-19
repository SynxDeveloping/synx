import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';

// ---------------------------------------------------------------------
// Zdjęcia i pliki w zadaniu
// ---------------------------------------------------------------------

class TaskAttachments extends StatefulWidget {
  const TaskAttachments({super.key, required this.task});
  final Task task;

  @override
  State<TaskAttachments> createState() => _TaskAttachmentsState();
}

class _TaskAttachmentsState extends State<TaskAttachments> {
  bool _busy = false;

  Future<void> _add() async {
    final picker = ImagePicker();
    final camera = picker.supportsImageSource(ImageSource.camera);
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (camera)
              ListTile(
                leading: const Icon(Icons.photo_camera_outlined),
                title: const Text('Zrób zdjęcie'),
                onTap: () => Navigator.pop(ctx, 'camera'),
              ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Wybierz zdjęcie'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.attach_file_rounded),
              title: const Text('Dodaj plik'),
              onTap: () => Navigator.pop(ctx, 'file'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return;

    XFile? file;
    try {
      file = switch (choice) {
        'camera' => await picker.pickImage(source: ImageSource.camera, maxWidth: 2048, maxHeight: 2048, imageQuality: 82),
        'gallery' => await picker.pickImage(source: ImageSource.gallery, maxWidth: 2048, maxHeight: 2048, imageQuality: 82),
        _ => await openFile(),
      };
    } catch (_) {
      if (mounted) showSnack(context, 'Brak dostępu do aparatu lub zdjęć — sprawdź uprawnienia aplikacji.', error: true);
      return;
    }
    if (file == null || !mounted) return;

    final picked = file;
    final repo = context.repoRead;
    setState(() => _busy = true);
    final ok = await guarded(context, () async {
      final bytes = await picked.readAsBytes();
      var name = picked.name;
      var mime = picked.mimeType;
      if (choice != 'file') {
        mime ??= 'image/jpeg';
        if (!RegExp(r'\.(png|jpe?g|gif|webp|heic)$', caseSensitive: false).hasMatch(name)) name = '$name.jpg';
      }
      await repo.uploadDocument(
        name: name,
        bytes: bytes,
        mimeType: mime,
        taskId: widget.task.id,
        projectId: widget.task.projectId,
      );
    });
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) showSnack(context, choice == 'file' ? 'Dodano plik' : 'Dodano zdjęcie');
  }

  Future<void> _delete(DocumentFile d) async {
    final repo = context.repoRead;
    final ok = await confirmDialog(context, title: 'Usunąć ${d.isImage ? 'zdjęcie' : 'plik'}?', message: d.name);
    if (!ok || !mounted) return;
    await guarded(context, () => repo.deleteDocument(d));
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final docs = repo.documents(taskId: widget.task.id);
    final photos = docs.where((d) => d.isImage).toList();
    final files = docs.where((d) => !d.isImage).toList();
    bool canDelete(DocumentFile d) => repo.canWrite && (d.uploadedBy == repo.userId || repo.canManage);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Zdjęcia i pliki', style: context.text.titleSmall),
            if (docs.isNotEmpty) ...[const SizedBox(width: 8), CountPill(docs.length)],
            const Spacer(),
            if (repo.canWrite)
              _busy
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)),
                    )
                  : TextButton.icon(
                      onPressed: _add,
                      icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                      label: const Text('Dodaj'),
                    ),
          ],
        ),
        if (docs.isEmpty)
          Text(
            'Brak — dodaj zdjęcie wykonanej pracy albo dokument.',
            style: context.text.bodySmall?.copyWith(color: p.textMuted),
          ),
        if (photos.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final d in photos)
                _Thumb(
                  doc: d,
                  onOpen: () => _openViewer(context, photos, photos.indexOf(d)),
                  onDelete: canDelete(d) ? () => _delete(d) : null,
                ),
            ],
          ),
        ],
        for (final d in files)
          ListTile(
            contentPadding: EdgeInsets.zero,
            leading: Icon(Icons.insert_drive_file_outlined, color: p.gold),
            title: Text(d.name, maxLines: 1, overflow: TextOverflow.ellipsis),
            subtitle: Text(
              [repo.memberName(d.uploadedBy), if (d.createdAt != null) Dates.relative(d.createdAt!)].join(' · '),
              style: context.text.bodySmall?.copyWith(color: p.textMuted),
            ),
            onTap: () => guarded(context, () => repo.openDocument(d)),
            trailing: canDelete(d)
                ? IconButton(tooltip: 'Usuń', icon: const Icon(Icons.delete_outline_rounded), onPressed: () => _delete(d))
                : null,
          ),
      ],
    );
  }
}

class _Thumb extends StatelessWidget {
  const _Thumb({required this.doc, required this.onOpen, this.onDelete});
  final DocumentFile doc;
  final VoidCallback onOpen;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    return GestureDetector(
      onTap: onOpen,
      onLongPress: onDelete,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(12),
        child: Container(
          width: 96,
          height: 96,
          color: p.textMuted.withValues(alpha: 0.12),
          child: FutureBuilder<String>(
            future: repo.fileUrl(doc),
            builder: (context, snap) {
              if (snap.hasError) return Icon(Icons.cloud_off_rounded, color: p.textMuted);
              if (!snap.hasData) return const Center(child: CircularProgressIndicator(strokeWidth: 2));
              return Image.network(
                snap.data!,
                fit: BoxFit.cover,
                cacheWidth: 300,
                errorBuilder: (_, _, _) => Icon(Icons.broken_image_outlined, color: p.textMuted),
              );
            },
          ),
        ),
      ),
    );
  }
}

void _openViewer(BuildContext context, List<DocumentFile> photos, int start) {
  final repo = context.repoRead;
  Navigator.of(context).push(
    MaterialPageRoute<void>(
      fullscreenDialog: true,
      builder: (ctx) {
        final controller = PageController(initialPage: start);
        return Scaffold(
          backgroundColor: Colors.black,
          appBar: AppBar(backgroundColor: Colors.black, foregroundColor: Colors.white),
          body: PageView.builder(
            controller: controller,
            itemCount: photos.length,
            itemBuilder: (ctx, i) {
              final d = photos[i];
              return Column(
                children: [
                  Expanded(
                    child: InteractiveViewer(
                      maxScale: 5,
                      child: Center(
                        child: FutureBuilder<String>(
                          future: repo.fileUrl(d),
                          builder: (ctx, snap) =>
                              snap.hasData ? Image.network(snap.data!, fit: BoxFit.contain) : const CircularProgressIndicator(),
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      [
                        repo.memberName(d.uploadedBy),
                        if (d.createdAt != null) '${Dates.numeric(d.createdAt!)} ${Dates.time(d.createdAt!)}',
                      ].join(' · '),
                      style: const TextStyle(color: Colors.white70),
                    ),
                  ),
                ],
              );
            },
          ),
        );
      },
    ),
  );
}

// ---------------------------------------------------------------------
// Komentarze w zadaniu
// ---------------------------------------------------------------------

class TaskComments extends StatefulWidget {
  const TaskComments({super.key, required this.task});
  final Task task;

  @override
  State<TaskComments> createState() => _TaskCommentsState();
}

class _TaskCommentsState extends State<TaskComments> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    final repo = context.repoRead;
    if (_text.text.trim().isEmpty) return;
    if (guardedSync(context, () => repo.addComment(widget.task.id, _text.text))) {
      _text.clear();
      FocusScope.of(context).unfocus();
    }
  }

  Future<void> _delete(TaskComment c) async {
    final repo = context.repoRead;
    if (!await confirmDialog(context, title: 'Usunąć komentarz?', message: c.body)) return;
    if (mounted) guardedSync(context, () => repo.deleteComment(c));
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final comments = repo.commentsFor(widget.task.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Komentarze', style: context.text.titleSmall),
            if (comments.isNotEmpty) ...[const SizedBox(width: 8), CountPill(comments.length)],
          ],
        ),
        const SizedBox(height: 8),
        if (comments.isEmpty) Text('Brak komentarzy.', style: context.text.bodySmall?.copyWith(color: p.textMuted)),
        for (final c in comments)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Avatar(repo.memberName(c.authorId), size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.fromLTRB(12, 8, 6, 10),
                    decoration: BoxDecoration(
                      color: c.authorId == repo.userId
                          ? SynxColors.gold.withValues(alpha: 0.10)
                          : p.textMuted.withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                [
                                  repo.memberName(c.authorId).isEmpty ? 'Użytkownik' : repo.memberName(c.authorId),
                                  if (c.createdAt != null) Dates.relative(c.createdAt!.toLocal()),
                                ].join(' · '),
                                style: context.text.labelSmall?.copyWith(color: p.textMuted),
                              ),
                            ),
                            if (repo.canDeleteComment(c))
                              InkWell(
                                borderRadius: BorderRadius.circular(12),
                                onTap: () => _delete(c),
                                child: Padding(
                                  padding: const EdgeInsets.all(4),
                                  child: Icon(Icons.close_rounded, size: 16, color: p.textMuted),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        SelectableText(c.body, style: context.text.bodyMedium),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        if (repo.canWrite)
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 5,
                  maxLength: 4000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(hintText: 'Napisz komentarz…', counterText: ''),
                  onSubmitted: (_) => _send(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(tooltip: 'Wyślij', onPressed: _send, icon: const Icon(Icons.send_rounded)),
            ],
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------
// Lista kontrolna w zadaniu
// ---------------------------------------------------------------------

class TaskChecklist extends StatefulWidget {
  const TaskChecklist({super.key, required this.task});
  final Task task;

  @override
  State<TaskChecklist> createState() => _TaskChecklistState();
}

class _TaskChecklistState extends State<TaskChecklist> {
  final _text = TextEditingController();
  final _focus = FocusNode();

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _add() {
    final repo = context.repoRead;
    if (_text.text.trim().isEmpty) return;
    if (guardedSync(context, () => repo.addChecklistItem(widget.task.id, _text.text))) {
      _text.clear();
      _focus.requestFocus();
    }
  }

  Future<void> _rename(ChecklistItem c) async {
    final repo = context.repoRead;
    final ctrl = TextEditingController(text: c.title);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Zmień punkt'),
        content: TextField(controller: ctrl, autofocus: true, maxLength: 300),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, '\u0000delete'),
            child: const Text('Usuń', style: TextStyle(color: SynxColors.danger)),
          ),
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Anuluj')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Zapisz')),
        ],
      ),
    );
    if (v == null || !mounted) return;
    if (v == '\u0000delete') {
      guardedSync(context, () => repo.deleteChecklistItem(c));
    } else {
      guardedSync(context, () => repo.renameChecklistItem(c, v));
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final items = repo.checklistFor(widget.task.id);
    final done = items.where((c) => c.done).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text('Lista kontrolna', style: context.text.titleSmall),
            if (items.isNotEmpty) ...[
              const SizedBox(width: 8),
              Text('$done/${items.length}', style: context.text.labelMedium?.copyWith(color: p.gold)),
            ],
          ],
        ),
        if (items.isNotEmpty) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: done / items.length,
              minHeight: 4,
              color: p.gold,
              backgroundColor: p.textMuted.withValues(alpha: 0.15),
            ),
          ),
        ],
        const SizedBox(height: 4),
        for (final c in items)
          CheckboxListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            controlAffinity: ListTileControlAffinity.leading,
            value: c.done,
            onChanged: repo.canWrite ? (_) => guardedSync(context, () => repo.toggleChecklistItem(c)) : null,
            title: Text(
              c.title,
              style: context.text.bodyMedium?.copyWith(
                decoration: c.done ? TextDecoration.lineThrough : null,
                color: c.done ? p.textMuted : null,
              ),
            ),
            subtitle: c.done && c.doneBy != null && c.doneBy != repo.userId
                ? Text('Odhaczył(a): ${repo.memberName(c.doneBy)}', style: context.text.labelSmall?.copyWith(color: p.textMuted))
                : null,
            secondary: repo.canWrite
                ? IconButton(
                    tooltip: 'Zmień lub usuń',
                    icon: const Icon(Icons.more_horiz_rounded, size: 18),
                    onPressed: () => _rename(c),
                  )
                : null,
          ),
        if (repo.canWrite)
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  focusNode: _focus,
                  maxLength: 300,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    hintText: 'Dodaj punkt, np. „Zamówić materiał”',
                    counterText: '',
                    prefixIcon: Icon(Icons.add_task_rounded),
                  ),
                  onSubmitted: (_) => _add(),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(tooltip: 'Dodaj', onPressed: _add, icon: const Icon(Icons.add_rounded)),
            ],
          ),
      ],
    );
  }
}
