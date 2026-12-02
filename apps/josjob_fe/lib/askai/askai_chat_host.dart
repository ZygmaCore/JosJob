import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../services/askai_api.dart';
import '../services/session.dart';
import '../services/ui_preferences.dart';
import '../services/workflow_client.dart';
import '../theme/app_theme.dart';
import 'askai_page.dart';

typedef AskaiChatContext = ({
  String mode,
  String? courseId,
  String? classId,
  String? jobId,
});

class AskaiChatController extends ChangeNotifier {
  bool isOpen = false;
  int revision = 0;
  AskaiChatContext selection = (
    mode: 'career',
    courseId: null,
    classId: null,
    jobId: null,
  );

  void open({
    String mode = 'career',
    String? courseId,
    String? classId,
    String? jobId,
    bool reset = false,
  }) {
    final next = (
      mode: mode,
      courseId: courseId,
      classId: classId,
      jobId: jobId,
    );
    if (reset || selection != next) revision++;
    selection = next;
    isOpen = true;
    notifyListeners();
  }

  void toggle() {
    isOpen = !isOpen;
    notifyListeners();
  }

  void close() {
    if (!isOpen) return;
    isOpen = false;
    notifyListeners();
  }

  void reset() {
    isOpen = false;
    selection = (mode: 'career', courseId: null, classId: null, jobId: null);
    revision++;
    notifyListeners();
  }

  String get route => Uri(
    path: '/askai',
    queryParameters: {
      'mode': selection.mode,
      if (selection.courseId != null) 'course_id': selection.courseId!,
      if (selection.classId != null) 'class_id': selection.classId!,
      if (selection.jobId != null) 'job_id': selection.jobId!,
    },
  ).toString();
}

/// Opens the same assistant from a course, job or the global launcher.
void openAskai(
  BuildContext context, {
  String mode = 'career',
  String? courseId,
  String? classId,
  String? jobId,
}) {
  final controller = context
      .findAncestorWidgetOfExactType<_AskaiChatScope>()
      ?.controller;
  if (controller != null) {
    controller.open(
      mode: mode,
      courseId: courseId,
      classId: classId,
      jobId: jobId,
      reset: true,
    );
  } else {
    final uri = Uri(
      path: '/askai',
      queryParameters: {
        'mode': mode,
        'course_id': ?courseId,
        'class_id': ?classId,
        'job_id': ?jobId,
      },
    );
    Navigator.of(context).pushNamed(uri.toString());
  }
}

class _AskaiChatScope extends InheritedWidget {
  final AskaiChatController controller;
  const _AskaiChatScope({required this.controller, required super.child});
  @override
  bool updateShouldNotify(_AskaiChatScope oldWidget) =>
      controller != oldWidget.controller;
}

/// The launcher artwork can be replaced by a mascot without changing the chat.
class AskaiLauncher extends StatelessWidget {
  final bool isOpen;
  final VoidCallback onPressed;
  final FocusNode? focusNode;
  final Widget? artwork;
  const AskaiLauncher({
    super.key,
    required this.isOpen,
    required this.onPressed,
    this.focusNode,
    this.artwork,
  });

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(30),
      boxShadow: [
        BoxShadow(
          color: AppColors.brandBlue.withValues(alpha: .24),
          blurRadius: 24,
          offset: const Offset(0, 7),
        ),
      ],
    ),
    child: FilledButton.icon(
      key: const ValueKey('askai-launcher'),
      focusNode: focusNode,
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        backgroundColor: AppColors.brandBlue,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 21, vertical: 19),
        shape: const StadiumBorder(),
      ),
      icon: isOpen
          ? const Icon(Icons.close_rounded, size: 21)
          : artwork ?? const Icon(Icons.chat_bubble_outline_rounded, size: 21),
      label: Text(
        isOpen ? 'Close JosJob' : 'ASK JosJob',
        style: const TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
  );
}

class AskaiChatHost extends StatefulWidget {
  final AskaiChatController controller;
  final GlobalKey<NavigatorState> navigatorKey;
  final Widget child;
  final AskaiApi? api;
  final WorkflowAuthorize? authorize;
  const AskaiChatHost({
    super.key,
    required this.controller,
    required this.navigatorKey,
    required this.child,
    this.api,
    this.authorize,
  });
  @override
  State<AskaiChatHost> createState() => _AskaiChatHostState();
}

class _AskaiChatHostState extends State<AskaiChatHost> {
  final _launcherFocus = FocusNode();
  final _panelFocus = FocusScopeNode();
  String? _account;

  @override
  void initState() {
    super.initState();
    _account = Session.instance.user?.id;
    widget.controller.addListener(_changed);
    Session.instance.addListener(_sessionChanged);
  }

  void _changed() {
    setState(() {});
    if (widget.controller.isOpen) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && widget.controller.isOpen) _panelFocus.requestFocus();
      });
    }
  }

  void _sessionChanged() {
    if (_account != Session.instance.user?.id) {
      _account = Session.instance.user?.id;
      widget.controller.reset();
    }
  }

  void _close() {
    widget.controller.close();
    _launcherFocus.requestFocus();
  }

  BuildContext _navigationContext() =>
      widget.navigatorKey.currentState!.overlay!.context;

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    Session.instance.removeListener(_sessionChanged);
    _launcherFocus.dispose();
    _panelFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final open = widget.controller.isOpen;
    final selection = widget.controller.selection;
    final media = MediaQuery.of(context);
    final compact = media.size.width < 600;
    final duration = media.disableAnimations
        ? Duration.zero
        : const Duration(milliseconds: 240);
    return _AskaiChatScope(
      controller: widget.controller,
      child: Stack(
        fit: StackFit.expand,
        children: [
          ExcludeSemantics(
            excluding: open,
            child: ExcludeFocus(excluding: open, child: widget.child),
          ),
          IgnorePointer(
            ignoring: !open,
            child: AnimatedOpacity(
              duration: duration,
              opacity: open ? 1 : 0,
              child: GestureDetector(
                key: const ValueKey('askai-backdrop'),
                onTap: _close,
                child: ColoredBox(color: AppColors.navy.withValues(alpha: .16)),
              ),
            ),
          ),
          Positioned(
            key: const ValueKey('askai-launcher-position'),
            right: compact ? 16 : 24,
            bottom: 24 + media.viewInsets.bottom + media.viewPadding.bottom,
            child: Offstage(
              offstage: compact && open,
              child: ExcludeFocus(
                excluding: compact && open,
                child: AskaiLauncher(
                  isOpen: open,
                  onPressed: open ? _close : widget.controller.toggle,
                  focusNode: _launcherFocus,
                ),
              ),
            ),
          ),
          Positioned(
            key: const ValueKey('askai-panel-position'),
            left: compact ? 0 : 16,
            top: compact ? 0 : 16,
            bottom: (compact ? 0 : 16) + media.viewInsets.bottom,
            width: compact ? media.size.width : 420,
            child: AnimatedSlide(
              duration: duration,
              curve: Curves.easeOutCubic,
              offset: open ? Offset.zero : const Offset(-1.15, 0),
              child: IgnorePointer(
                ignoring: !open,
                child: ExcludeSemantics(
                  excluding: !open,
                  child: ExcludeFocus(
                    excluding: !open,
                    child: FocusScope(
                      node: _panelFocus,
                      child: CallbackShortcuts(
                        bindings: {
                          const SingleActivator(LogicalKeyboardKey.escape):
                              _close,
                        },
                        child: Semantics(
                          label: 'JosJob chat',
                          scopesRoute: true,
                          namesRoute: true,
                          explicitChildNodes: true,
                          child: Material(
                            key: const ValueKey('askai-chat-panel'),
                            color: Colors.white,
                            elevation: 20,
                            shadowColor: AppColors.navy.withValues(alpha: .15),
                            borderRadius: BorderRadius.circular(
                              compact ? 0 : 22,
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: MediaQuery.removeViewInsets(
                              context: context,
                              removeBottom: true,
                              child: HeroControllerScope.none(
                                child: Navigator(
                                  key: ValueKey((
                                    widget.controller.revision,
                                    _account,
                                  )),
                                  onGenerateRoute: (_) =>
                                      MaterialPageRoute<void>(
                                        builder: (_) =>
                                            Session.instance.isSignedIn ||
                                                widget.authorize != null
                                            ? AskaiPage(
                                                key: ValueKey((
                                                  widget.controller.revision,
                                                  _account,
                                                )),
                                                initialMode: selection.mode,
                                                courseId: selection.courseId,
                                                classId: selection.classId,
                                                jobId: selection.jobId,
                                                api: widget.api,
                                                authorize: widget.authorize,
                                                onClose: _close,
                                                navigationContext:
                                                    _navigationContext,
                                                onOpenSource: _close,
                                              )
                                            : _signIn(),
                                      ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _signIn() => SafeArea(
    child: Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'JosJob',
                  style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
                ),
              ),
              IconButton(
                tooltip: 'Close JosJob',
                onPressed: _close,
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const Spacer(),
          const Icon(
            Icons.chat_bubble_outline_rounded,
            color: AppColors.brandBlue,
            size: 40,
          ),
          const SizedBox(height: 22),
          const Text(
            'Your next step starts with a conversation.',
            style: TextStyle(
              fontSize: 26,
              height: 1.2,
              fontWeight: FontWeight.w700,
              color: AppColors.navy,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Sign in to chat about your courses, explore jobs, and build your skills.',
            style: TextStyle(fontSize: 14, height: 1.7, color: AppColors.body),
          ),
          const SizedBox(height: 24),
          FilledButton(
            key: const ValueKey('askai-sign-in'),
            onPressed: () async {
              await AuthContinuation.remember(widget.controller.route);
              if (!mounted) return;
              _close();
              widget.navigatorKey.currentState!.pushNamed('/login');
            },
            child: const Text('Sign in to chat'),
          ),
          const Spacer(flex: 2),
        ],
      ),
    ),
  );
}
