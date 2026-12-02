import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import '../services/askai_api.dart';
import '../services/session.dart';
import '../services/workflow_client.dart';
import '../services/courses_api.dart';
import '../services/open_link.dart';
import '../explore/explore_page.dart' show showCatalogCourse;
import '../theme/app_theme.dart';

class AskaiPage extends StatefulWidget {
  final String initialMode;
  final String? courseId, classId, jobId;
  final AskaiApi? api;
  final CoursesApi? coursesApi;
  final WorkflowAuthorize? authorize;
  final VoidCallback? onClose;
  final BuildContext Function()? navigationContext;
  final VoidCallback? onOpenSource;
  const AskaiPage({
    super.key,
    this.initialMode = 'career',
    this.courseId,
    this.classId,
    this.jobId,
    this.api,
    this.coursesApi,
    this.authorize,
    this.onClose,
    this.navigationContext,
    this.onOpenSource,
  });
  @override
  State<AskaiPage> createState() => _AskaiPageState();
}

class _Turn {
  final String question;
  final AskaiAnswer answer;
  _Turn(this.question, this.answer);
}

class _AskaiPageState extends State<AskaiPage> {
  late final _api = widget.api ?? AskaiApi();
  late final _coursesApi = widget.coursesApi ?? CoursesApi();
  late String _mode = widget.initialMode;
  late String? _courseId = widget.courseId;
  final _question = TextEditingController();
  final _scroll = ScrollController();
  final _turns = <_Turn>[];
  List<EnrolledCourse> _courses = [];
  List<AskaiCitation> _availableSources = [];
  bool _includeCv = false, _busy = false, _loadingCourses = false;
  String? _error, _courseError;
  String? _pendingQuestion;
  String? _clarificationFor;
  bool _settingsOpen = false;
  int _generation = 0;
  String? _account;
  Future<T> _auth<T>(Future<T> Function(String) call) =>
      (widget.authorize ?? Session.instance.runAuthed)(call);

  @override
  void initState() {
    super.initState();
    _account = Session.instance.user?.id;
    _settingsOpen = _mode == 'learning' && _courseId == null;
    Session.instance.addListener(_sessionChanged);
    if (_mode == 'learning' && _courseId == null) _loadCourses();
  }

  void _sessionChanged() {
    final account = Session.instance.user?.id;
    if (_account != account || !Session.instance.isSignedIn) {
      _account = account;
      _question.clear();
      _courses = [];
      _courseId = null;
      _includeCv = false;
      _reset();
    }
  }

  void _reset() {
    if (!mounted) return;
    setState(() {
      _generation++;
      _turns.clear();
      _availableSources = [];
      _busy = false;
      _error = null;
      _pendingQuestion = null;
      _clarificationFor = null;
    });
  }

  Future<void> _loadCourses() async {
    final generation = _generation;
    setState(() {
      _loadingCourses = true;
      _courseError = null;
    });
    try {
      final courses = await _auth(_coursesApi.listEnrollments);
      if (mounted && generation == _generation) {
        setState(
          () => _courses = courses.where((c) => c.courseId != null).toList(),
        );
      }
    } catch (_) {
      if (mounted && generation == _generation) {
        setState(() => _courseError = 'Could not load your enrolled courses.');
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loadingCourses = false);
      }
    }
  }

  Future<void> _ask() async {
    final question = _question.text.trim();
    final clarificationFor = _clarificationFor;
    if (_busy ||
        question.isEmpty ||
        (_mode == 'learning' && _courseId == null)) {
      return;
    }
    FocusScope.of(context).unfocus();
    final generation = _generation;
    final account = Session.instance.user?.id;
    setState(() {
      _busy = true;
      _question.clear();
      _error = null;
      _availableSources = [];
      _pendingQuestion = question;
    });
    _scrollToBottom();
    final requestContext = <String, dynamic>{
      'mode': _mode,
      if (_mode == 'learning') ...{
        'course_id': _courseId,
        if (widget.classId != null && _courseId == widget.courseId)
          'class_id': widget.classId,
      } else ...{
        if (widget.jobId != null) 'job_id': widget.jobId,
        'include_my_cv': _includeCv,
      },
    };
    final requestId = const Uuid().v4();
    try {
      final answer = await _auth(
        (token) => _api.ask(
          token,
          requestId: requestId,
          question: question,
          context: requestContext,
          clarificationFor: clarificationFor,
        ),
      );
      if (!mounted ||
          generation != _generation ||
          account != Session.instance.user?.id) {
        return;
      }
      setState(() {
        _turns.add(_Turn(question, answer));
        if (_turns.length > 20) _turns.removeAt(0);
        _question.clear();
        _clarificationFor = answer.status == 'needs_clarification'
            ? _clarificationContext(clarificationFor, question)
            : null;
      });
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = e.toString();
          _question.text = question;
          if (e is WorkflowException && e.details?['sources'] is List) {
            _availableSources = (e.details!['sources'] as List)
                .whereType<Map<String, dynamic>>()
                .map(AskaiCitation.fromJson)
                .toList();
          }
        });
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() {
          _busy = false;
          _pendingQuestion = null;
        });
        _scrollToBottom();
      }
    }
  }

  String _clarificationContext(String? previous, String question) {
    final text = [?previous, question].join('\n');
    final characters = text.runes.toList();
    return String.fromCharCodes(
      characters.skip(characters.length > 4000 ? characters.length - 4000 : 0),
    );
  }

  Future<void> _openSource(AskaiCitation source) async {
    final generation = _generation;
    final navigationContext = widget.navigationContext?.call() ?? context;
    try {
      if (source.kind == 'document') {
        final url = await _auth((token) => _api.sourceUrl(token, source.route));
        if (mounted && generation == _generation) openLink(url);
      } else if (source.kind == 'course') {
        final uri = Uri.parse(source.route);
        final detail = await _auth(
          (token) =>
              _coursesApi.getCourse(token, uri.queryParameters['course_id']!),
        );
        if (!mounted || generation != _generation) return;
        if (!navigationContext.mounted) return;
        widget.onOpenSource?.call();
        await showCatalogCourse(
          navigationContext,
          CourseSummary(
            id: detail.id,
            title: detail.title,
            description: detail.description,
            industries: detail.industries,
            classCount: detail.classes.length,
            currency: detail.currency,
            priceCents: detail.priceCents,
            sectionName: detail.sectionName,
          ),
        );
      } else if (source.kind == 'job' || source.kind == 'my_profile') {
        final uri = Uri.parse(source.route);
        if (!uri.hasScheme &&
            !uri.hasAuthority &&
            (uri.path.startsWith('/jobs/') || uri.path == '/dashboard')) {
          widget.onOpenSource?.call();
          await Navigator.of(navigationContext).pushNamed(source.route);
          // Profile/permissions may have changed while the user was away.
          _reset();
        }
      }
    } catch (e) {
      if (mounted && generation == _generation) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  @override
  void dispose() {
    _generation++;
    Session.instance.removeListener(_sessionChanged);
    _question.dispose();
    _scroll.dispose();
    if (widget.api == null) _api.close();
    if (widget.coursesApi == null) _coursesApi.close();
    super.dispose();
  }

  void _scrollToBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (mounted && _scroll.hasClients) {
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOut,
      );
    }
  });

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: Colors.white,
    body: SafeArea(
      child: Column(
        children: [
          _header(),
          _contextBar(),
          AnimatedSize(
            duration: const Duration(milliseconds: 180),
            alignment: Alignment.topCenter,
            child: _settingsOpen
                ? ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * .3,
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
                      child: _contextPicker(),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
          const Divider(height: 1, color: Color(0xFFEDF0F5)),
          Expanded(
            child: ListView(
              key: const ValueKey('askai-messages'),
              controller: _scroll,
              padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
              children: [
                if (_turns.isEmpty && !_busy) _welcome(),
                for (final turn in _turns) ...[
                  _userBubble(turn.question),
                  _assistantBubble(turn.answer),
                ],
                if (_pendingQuestion != null) ...[
                  _userBubble(_pendingQuestion!),
                  _thinking(),
                ],
                if (_error != null)
                  Container(
                    key: const ValueKey('askai-error'),
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFFFFF3F2),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontSize: 13,
                        height: 1.5,
                      ),
                    ),
                  ),
                for (final source in _availableSources) _sourceLink(source),
              ],
            ),
          ),
          _composer(),
        ],
      ),
    ),
  );

  Widget _header() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 18, 12, 10),
    child: Row(
      children: [
        _avatar(size: 38),
        const SizedBox(width: 11),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'JosJob',
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy,
                ),
              ),
              Text(
                'Your learning & career companion',
                style: TextStyle(fontSize: 11, color: AppColors.body),
              ),
            ],
          ),
        ),
        IconButton(
          key: const ValueKey('askai-clear'),
          tooltip: 'New chat',
          onPressed: () {
            _question.clear();
            _reset();
          },
          icon: const Icon(Icons.edit_square, size: 19),
          color: AppColors.body,
        ),
        if (widget.onClose != null)
          IconButton(
            key: const ValueKey('askai-close'),
            tooltip: 'Close JosJob',
            onPressed: widget.onClose,
            icon: const Icon(Icons.close_rounded, size: 21),
            color: AppColors.body,
          ),
      ],
    ),
  );

  Widget _contextBar() => Padding(
    padding: const EdgeInsets.fromLTRB(20, 4, 14, 12),
    child: Row(
      children: [
        Expanded(
          child: SegmentedButton<String>(
            key: const ValueKey('askai-mode'),
            showSelectedIcon: false,
            style: SegmentedButton.styleFrom(
              visualDensity: VisualDensity.compact,
              textStyle: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              selectedBackgroundColor: AppColors.tintBlue,
              selectedForegroundColor: AppColors.brandBlue,
              side: const BorderSide(color: Color(0xFFE5EAF2)),
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            ),
            segments: const [
              ButtonSegment(value: 'learning', label: Text('Learning')),
              ButtonSegment(value: 'career', label: Text('Career')),
            ],
            selected: {_mode},
            onSelectionChanged: (selection) {
              _reset();
              setState(() {
                _mode = selection.first;
                _includeCv = false;
                _loadingCourses = false;
                _settingsOpen = _mode == 'learning';
              });
              if (_mode == 'learning' && _courseId == null) _loadCourses();
            },
          ),
        ),
        const SizedBox(width: 8),
        IconButton(
          key: const ValueKey('askai-settings'),
          tooltip: _settingsOpen ? 'Hide chat context' : 'Chat context',
          isSelected: _settingsOpen,
          onPressed: () => setState(() => _settingsOpen = !_settingsOpen),
          style: IconButton.styleFrom(
            backgroundColor: _settingsOpen
                ? AppColors.tintBlue
                : Colors.transparent,
            foregroundColor: AppColors.brandBlue,
          ),
          icon: const Icon(Icons.tune_rounded, size: 20),
        ),
      ],
    ),
  );

  Widget _welcome() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 20),
      _avatar(size: 46),
      const SizedBox(height: 18),
      const Text(
        "Hi, I'm JosJob.",
        style: TextStyle(
          fontSize: 25,
          height: 1.2,
          fontWeight: FontWeight.w700,
          color: AppColors.navy,
          letterSpacing: -.6,
        ),
      ),
      const SizedBox(height: 10),
      Text(
        _mode == 'learning'
            ? 'Let’s work through it together. Ask me about your course materials.'
            : 'Let’s find your next step. Ask me about jobs, skills, or what to learn next.',
        style: const TextStyle(
          fontSize: 14,
          height: 1.65,
          color: AppColors.body,
        ),
      ),
      const SizedBox(height: 26),
      const Text(
        'A LITTLE INSPIRATION',
        style: TextStyle(
          fontSize: 10,
          letterSpacing: 1.2,
          fontWeight: FontWeight.w600,
          color: AppColors.body,
        ),
      ),
      const SizedBox(height: 10),
      for (final prompt
          in _mode == 'learning'
              ? [
                  'Explain the key ideas in this course',
                  'Help me understand a difficult topic',
                ]
              : [
                  'What skills should I build next?',
                  'What do employers look for in this role?',
                ])
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(
              alignment: Alignment.centerLeft,
              foregroundColor: AppColors.navy,
              side: const BorderSide(color: Color(0xFFE5EAF2)),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
            onPressed: () {
              _question.text = prompt;
              setState(() {});
            },
            child: Row(
              children: [
                Expanded(
                  child: Text(prompt, style: const TextStyle(fontSize: 12)),
                ),
                const SizedBox(width: 8),
                const Icon(
                  Icons.north_west_rounded,
                  size: 15,
                  color: AppColors.brandBlue,
                ),
              ],
            ),
          ),
        ),
    ],
  );

  Widget _avatar({double size = 28}) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: AppColors.tintBlue,
      borderRadius: BorderRadius.circular(size * .32),
    ),
    child: Icon(
      Icons.auto_awesome_rounded,
      size: size * .47,
      color: AppColors.brandBlue,
    ),
  );

  Widget _userBubble(String question) => Align(
    alignment: Alignment.centerRight,
    child: Container(
      key: const ValueKey('askai-user-message'),
      constraints: const BoxConstraints(maxWidth: 340),
      margin: const EdgeInsets.only(left: 34, top: 18, bottom: 20),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      decoration: const BoxDecoration(
        color: AppColors.brandBlue,
        borderRadius: BorderRadius.only(
          topLeft: Radius.circular(18),
          topRight: Radius.circular(18),
          bottomLeft: Radius.circular(18),
          bottomRight: Radius.circular(4),
        ),
      ),
      child: SelectableText(
        question,
        style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.6),
      ),
    ),
  );

  Widget _assistantBubble(AskaiAnswer answer) => Padding(
    padding: const EdgeInsets.only(bottom: 18),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _avatar(size: 24),
            const SizedBox(width: 7),
            const Text(
              'JosJob',
              style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          key: const ValueKey('askai-assistant-message'),
          width: double.infinity,
          padding: const EdgeInsets.all(15),
          decoration: const BoxDecoration(
            color: Color(0xFFF5F7FB),
            borderRadius: BorderRadius.only(
              topLeft: Radius.circular(4),
              topRight: Radius.circular(16),
              bottomLeft: Radius.circular(16),
              bottomRight: Radius.circular(16),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (answer.answerBasis == 'general_knowledge')
                const Padding(
                  key: ValueKey('askai-general-guidance'),
                  padding: EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'General AI guidance',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppColors.brandBlue,
                        ),
                      ),
                      SizedBox(height: 4),
                      Text(
                        'Not based on a matching JosJob source.',
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.5,
                          color: AppColors.body,
                        ),
                      ),
                    ],
                  ),
                ),
              SelectableText(
                answer.answer,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.7,
                  color: AppColors.navy,
                ),
              ),
              if (answer.cvContext == 'missing')
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'Add skills to your saved CV for a personalized comparison.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.5,
                      color: AppColors.body,
                    ),
                  ),
                ),
              if (answer.citations.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text(
                  'SOURCES',
                  style: TextStyle(
                    fontSize: 9,
                    letterSpacing: 1.1,
                    color: AppColors.body,
                  ),
                ),
                const SizedBox(height: 4),
                for (final source in answer.citations) _sourceLink(source),
              ],
              if (answer.relatedSources.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text(
                  'RELATED IN JOSJOB',
                  style: TextStyle(
                    fontSize: 9,
                    letterSpacing: 1.1,
                    color: AppColors.body,
                  ),
                ),
                const SizedBox(height: 4),
                for (final source in answer.relatedSources)
                  _sourceLink(source, related: true),
              ],
            ],
          ),
        ),
      ],
    ),
  );

  Widget _sourceLink(AskaiCitation source, {bool related = false}) => Padding(
    padding: const EdgeInsets.only(top: 5),
    child: TextButton(
      key: ValueKey('askai-source-${source.id}-${source.title}'),
      style: TextButton.styleFrom(
        alignment: Alignment.centerLeft,
        foregroundColor: AppColors.brandBlue,
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9)),
      ),
      onPressed: () => _openSource(source),
      child: Row(
        children: [
          const Icon(Icons.description_outlined, size: 15),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              related ? source.title : '[${source.id}] ${source.title}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 11, height: 1.5),
            ),
          ),
          const SizedBox(width: 6),
          const Icon(Icons.arrow_outward_rounded, size: 13),
        ],
      ),
    ),
  );

  Widget _thinking() => Padding(
    key: const ValueKey('askai-thinking'),
    padding: const EdgeInsets.only(bottom: 18),
    child: Row(
      children: [
        _avatar(),
        const SizedBox(width: 10),
        const SizedBox(
          width: 12,
          height: 12,
          child: CircularProgressIndicator(strokeWidth: 1.5),
        ),
        const SizedBox(width: 9),
        const Expanded(
          child: Text(
            'Looking through your sources…',
            style: TextStyle(fontSize: 12, color: AppColors.body),
          ),
        ),
      ],
    ),
  );

  bool get _canSend =>
      !_busy &&
      _question.text.trim().isNotEmpty &&
      (_mode != 'learning' || _courseId != null);

  Widget _composer() => Container(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: Color(0xFFEDF0F5))),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(14, 4, 6, 4),
          decoration: BoxDecoration(
            color: const Color(0xFFF5F7FB),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFE5EAF2)),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(LogicalKeyboardKey.enter): () {
                      if (_canSend && _question.value.composing.isCollapsed) {
                        _ask();
                      }
                    },
                  },
                  child: TextField(
                    key: const ValueKey('askai-question'),
                    controller: _question,
                    minLines: 1,
                    maxLines: 4,
                    maxLength: 2000,
                    enabled: !_busy,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      hintText: 'Message JosJob…',
                      semanticCounterText: 'Message JosJob',
                      counterText: '',
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      contentPadding: EdgeInsets.symmetric(vertical: 12),
                    ),
                    style: const TextStyle(fontSize: 13, height: 1.5),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Tooltip(
                  message: 'Send message',
                  child: FilledButton(
                    key: const ValueKey('askai-submit'),
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(36, 36),
                      maximumSize: const Size(36, 36),
                      padding: EdgeInsets.zero,
                      backgroundColor: AppColors.brandBlue,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: _canSend ? _ask : null,
                    child: const Icon(
                      Icons.arrow_upward_rounded,
                      size: 19,
                      semanticLabel: 'Send message',
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Ask naturally. I’ll ask if I need more detail.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 10, color: AppColors.body),
        ),
      ],
    ),
  );

  Widget _contextPicker() {
    if (_mode == 'career') {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.jobId != null)
            const Chip(label: Text('Context: the selected job')),
          CheckboxListTile(
            key: const ValueKey('askai-cv-opt-in'),
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text(
              'Use my saved CV skills',
              style: TextStyle(fontSize: 12),
            ),
            subtitle: const Text(
              'Only saved skills are shared with JosJob, never your CV file or contact details.',
              style: TextStyle(fontSize: 11, height: 1.5),
            ),
            value: _includeCv,
            onChanged: (value) {
              _reset();
              setState(() => _includeCv = value ?? false);
            },
          ),
        ],
      );
    }
    if (widget.courseId != null) {
      return const Chip(label: Text('Context: the selected course materials'));
    }
    if (_loadingCourses) return const LinearProgressIndicator();
    if (_courseError != null) {
      return TextButton(
        onPressed: _loadCourses,
        child: Text('$_courseError Try again'),
      );
    }
    final courses = {for (final c in _courses) c.courseId!: c.courseTitle};
    if (courses.isEmpty) {
      return const Text(
        'Enroll in a course to ask about its materials, or switch to Career.',
        style: TextStyle(fontSize: 12, height: 1.5, color: AppColors.body),
      );
    }
    return DropdownButtonFormField<String>(
      key: ValueKey('askai-course-$_courseId'),
      initialValue: _courseId,
      isExpanded: true,
      decoration: const InputDecoration(
        labelText: 'Course',
        isDense: true,
        border: OutlineInputBorder(),
      ),
      items: [
        for (final c in courses.entries)
          DropdownMenuItem(
            value: c.key,
            child: Text(c.value, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (value) {
        _reset();
        setState(() => _courseId = value);
      },
    );
  }
}
