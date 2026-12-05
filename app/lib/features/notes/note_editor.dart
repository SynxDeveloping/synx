import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_controller.dart';
import '../../core/data/models.dart';
import '../../core/data/repository.dart';
import '../../core/l10n/strings.dart';
import '../../core/theme/synx_colors.dart';
import '../../core/utils/dates.dart';
import '../../shared/widgets/common.dart';
import '../../shared/widgets/pickers.dart';

/// Edytor notatki z automatycznym zapisem.
class NoteEditor extends StatefulWidget {
  const NoteEditor({super.key, this.note, this.initialProjectId, this.embedded = false, this.onCreated, this.onClosed});
  final Note? note;
  final String? initialProjectId;
  final bool embedded;
  final ValueChanged<Note>? onCreated;
  final VoidCallback? onClosed;

  @override
  State<NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<NoteEditor> {
  late final TextEditingController _title;
  late final TextEditingController _content;
  Note? _note;
  String? _categoryId;
  String? _projectId;
  Set<String> _tagIds = {};
  bool _pinned = false;
  bool _dirty = false;
  Timer? _autosave;
  String _status = '';
  late Repository _repo; // zapamiętane, by zapisać także przy zamykaniu ekranu

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _repo = context.repoRead;
  }

  @override
  void initState() {
    super.initState();
    _note = widget.note;
    _title = TextEditingController(text: _note?.title ?? '');
    _content = TextEditingController(text: _note?.content ?? '');
    _categoryId = _note?.categoryId;
    _projectId = _note?.projectId ?? widget.initialProjectId;
    _pinned = _note?.isPinned ?? false;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _note != null) setState(() => _tagIds = context.repoRead.noteTagIds(_note!.id));
    });
  }

  @override
  void dispose() {
    _autosave?.cancel();
    if (_dirty) {
      // Zapis po zamknięciu ekranu — poza fazą budowania widżetów.
      final title = _title.text, content = _content.text;
      Future.microtask(() {
        try {
          _persist(title, content, notify: false);
        } catch (_) {}
      });
    }
    _title.dispose();
    _content.dispose();
    super.dispose();
  }

  void _changed() {
    _dirty = true;
    _autosave?.cancel();
    _autosave = Timer(const Duration(milliseconds: 1500), () => _saveNow());
    if (_status != 'Edytowanie…') setState(() => _status = 'Edytowanie…');
  }

  void _saveNow({bool silent = false}) {
    if (!_dirty) return;
    try {
      _persist(_title.text, _content.text);
      if (!silent && mounted) setState(() => _status = 'Zapisano ${Dates.time(DateTime.now())}');
    } catch (e) {
      if (!silent && mounted) showSnack(context, '$e', error: true);
    }
  }

  void _persist(String rawTitle, String content, {bool notify = true}) {
    final repo = _repo;
    if (!repo.canWrite) return;
    final title = rawTitle.trim();
    if (_note == null && title.isEmpty && content.trim().isEmpty) return;
    _dirty = false;
    if (_note == null) {
      final n = repo.createNote(title: title, content: content, categoryId: _categoryId, projectId: _projectId, pinned: _pinned);
      if (_tagIds.isNotEmpty) repo.saveNote(n, tagIds: _tagIds);
      _note = n;
      if (notify) widget.onCreated?.call(n);
    } else {
      final b = _note!;
      _note = repo.saveNote(
        Note(
          id: b.id,
          workspaceId: b.workspaceId,
          title: title.isEmpty ? 'Bez tytułu' : title,
          content: content,
          categoryId: _categoryId,
          projectId: _projectId,
          isPinned: _pinned,
          createdBy: b.createdBy,
          createdAt: b.createdAt,
        ),
        tagIds: _tagIds,
      );
    }
  }

  void _meta(VoidCallback f) {
    setState(f);
    _dirty = true;
    _saveNow();
  }

  Future<void> _delete() async {
    final n = _note;
    if (n == null) return _close();
    final repo = context.repoRead;
    if (!await confirmDialog(context, title: 'Usunąć notatkę?', message: '„${n.title}” zostanie usunięta.')) return;
    if (!mounted) return;
    _dirty = false;
    if (guardedSync(context, () => repo.deleteNote(n))) {
      showSnack(context, 'Usunięto notatkę', actionLabel: S.t.undo, onAction: () => repo.restoreNote(n));
      _close();
    }
  }

  void _close() {
    _saveNow(silent: true);
    if (widget.embedded) {
      widget.onClosed?.call();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final repo = context.repo;
    final p = context.synx;
    final readOnly = !repo.canWrite;
    final cat = repo.category(_categoryId);
    final project = repo.project(_projectId);

    final toolbar = Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        ActionChip(
          avatar: Icon(Icons.label_outline_rounded, size: 16, color: p.textMuted),
          label: Text(cat?.name ?? S.t.category),
          onPressed: readOnly
              ? null
              : () async {
                  final id = await pickCategory(context, CategoryScope.note, _categoryId);
                  if (id != null) _meta(() => _categoryId = id.isEmpty ? null : id);
                },
        ),
        ActionChip(
          avatar: Icon(Icons.folder_outlined, size: 16, color: p.textMuted),
          label: Text(project?.name ?? S.t.project),
          onPressed: readOnly
              ? null
              : () async {
                  final id = await pickProject(context, _projectId);
                  if (id != null) _meta(() => _projectId = id.isEmpty ? null : id);
                },
        ),
        TagEditor(selected: _tagIds, enabled: !readOnly, onChanged: (s) => _meta(() => _tagIds = s)),
      ],
    );

    final body = ListView(
      padding: EdgeInsets.fromLTRB(widget.embedded ? 32 : 20, 8, widget.embedded ? 32 : 20, 40),
      children: [
        TextField(
          controller: _title,
          readOnly: readOnly,
          autofocus: _note == null,
          style: context.text.headlineSmall,
          maxLength: 300,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            hintText: S.t.noteTitle,
            counterText: '',
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
          ),
          onChanged: (_) => _changed(),
        ),
        toolbar,
        const SizedBox(height: 12),
        Divider(color: p.divider),
        TextField(
          controller: _content,
          readOnly: readOnly,
          maxLines: null,
          minLines: 16,
          keyboardType: TextInputType.multiline,
          textCapitalization: TextCapitalization.sentences,
          style: context.text.bodyLarge?.copyWith(height: 1.6),
          decoration: InputDecoration(
            hintText: S.t.noteContent,
            filled: false,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            contentPadding: const EdgeInsets.symmetric(vertical: 12),
          ),
          onChanged: (_) => _changed(),
        ),
      ],
    );

    final actions = <Widget>[
      if (_status.isNotEmpty)
        Center(
          child: Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Text(_status, style: context.text.labelSmall?.copyWith(color: p.textMuted)),
          ),
        ),
      if (!readOnly)
        IconButton(
          tooltip: _pinned ? S.t.unpin : S.t.pin,
          icon: Icon(_pinned ? Icons.push_pin_rounded : Icons.push_pin_outlined, color: _pinned ? p.gold : null),
          onPressed: () => _meta(() => _pinned = !_pinned),
        ),
      if (!readOnly && _note != null)
        IconButton(tooltip: S.t.delete, icon: const Icon(Icons.delete_outline_rounded), onPressed: _delete),
    ];

    if (widget.embedded) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
            child: Row(
              children: [
                IconButton(tooltip: S.t.close, icon: const Icon(Icons.close_rounded), onPressed: _close),
                const Spacer(),
                ...actions,
              ],
            ),
          ),
          Expanded(child: body),
        ],
      );
    }

    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _saveNow(silent: true);
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: _close, tooltip: 'Wróć'),
          title: Text(_note == null ? S.t.newNote : ''),
          actions: [...actions, const SizedBox(width: 8)],
        ),
        body: body,
      ),
    );
  }
}
