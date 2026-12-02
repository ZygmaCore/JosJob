part of '../explore_page.dart';

// =========================================================================
// Course preview — a modal bottom sheet for one course: a gradient hero, its
// field(s), category, description, and the list of CLASSES (sessions) the
// student can enrol in. Enrolment is real: it fetches the course detail from
// GET /api/catalog/courses/:id and POSTs to /api/classes/:id/enroll.
// =========================================================================
class _CoursePreviewSheet extends StatefulWidget {
  final _Course course;
  final bool initialSaved;
  final ValueChanged<String>? onToggleSaved;
  final String? returnLabel;
  final String? returnTo;
  final CourseDetail? initialDetail;
  const _CoursePreviewSheet({
    required this.course,
    required this.initialSaved,
    this.onToggleSaved,
    this.returnTo,
    this.initialDetail,
    this.returnLabel,
  });

  @override
  State<_CoursePreviewSheet> createState() => _CoursePreviewSheetState();
}

class _CoursePreviewSheetState extends State<_CoursePreviewSheet> {
  final CoursesApi _api = CoursesApi();
  final _studyApi = StudyApi();
  Future<Map<String, dynamic>>? _study;
  final _sessionsKey = GlobalKey();

  late bool _saved = widget.initialSaved;

  CourseDetail? _detail;
  bool _loadingDetail = true;
  String? _detailError;

  final Set<String> _enrolledClassIds = {};
  String? _busyClassId; // the class currently enrolling / leaving
  bool _enrollmentConfirmed = false;

  @override
  void initState() {
    super.initState();
    _loadDetail(initial: true);
    final account = Session.instance.user?.id;
    if (widget.onToggleSaved == null && account != null) {
      const UiPreferences().savedCourses(account).then((ids) {
        if (mounted) setState(() => _saved = ids.contains(widget.course.id));
      });
    }
  }

  @override
  void dispose() {
    _api.close();
    _studyApi.close();
    super.dispose();
  }

  Future<void> _loadDetail({bool initial = false}) async {
    if (initial) {
      setState(() {
        _loadingDetail = true;
        _detailError = null;
      });
    }
    try {
      final d = initial && widget.initialDetail != null
          ? widget.initialDetail!
          : await Session.instance.runAuthed(
              (t) => _api.getCourse(t, widget.course.id),
            );
      if (!mounted) return;
      setState(() {
        _detail = d;
        if (d.hasCurriculum) {
          _study = Session.instance.runAuthed(
            (token) => _studyApi.get(token, d.id),
          );
        }
        _enrolledClassIds
          ..clear()
          ..addAll([
            for (final c in d.classes)
              if (c.enrolled) c.id,
          ]);
        _loadingDetail = false;
      });
    } on CourseApiException catch (e) {
      if (mounted && initial) {
        setState(() {
          _detailError = e.message;
          _loadingDetail = false;
        });
      }
    } catch (_) {
      if (mounted && initial) {
        setState(() {
          _detailError = 'Something went wrong. Please try again.';
          _loadingDetail = false;
        });
      }
    }
  }

  void _toggleSaved() {
    setState(() => _saved = !_saved);
    if (widget.onToggleSaved != null) {
      widget.onToggleSaved!(widget.course.id);
    } else {
      final account = Session.instance.user?.id;
      if (account != null) {
        const preferences = UiPreferences();
        preferences.savedCourses(account).then((ids) {
          if (_saved) {
            ids.add(widget.course.id);
          } else {
            ids.remove(widget.course.id);
          }
          return preferences.saveCourses(account, ids);
        });
      }
    }
  }

  Future<void> _enroll(CourseClass c) async {
    setState(() => _busyClassId = c.id);
    try {
      // Paid course with both gateways: let the student pick first (null =
      // picker dismissed — abort without calling the server).
      final gateway = await _pickGateway();
      if (gateway == null) return;

      final start = await Session.instance.runAuthed(
        (t) => _api.startEnroll(t, c.id, gateway: gateway),
      );
      if (!mounted) return;

      // FREE course: the server already enrolled us.
      if (start.free) {
        setState(() {
          _enrolledClassIds.add(c.id);
          _enrollmentConfirmed = true;
        });
        _soon(context, "You're enrolled in this session.");
        _loadDetail();
        return;
      }

      // MIDTRANS: Snap popup (web) or payment-page redirect; on success have
      // the server verify the transaction and grant the enrolment.
      if (start.gateway == 'midtrans') {
        final outcome = await _payWithMidtrans(start);
        if (!mounted) return;
        switch (outcome) {
          case SnapPayOutcome.success:
            await Session.instance.runAuthed(
              (t) => _api.confirmMidtransEnroll(t, c.id, start.orderId!),
            );
            if (!mounted) return;
            setState(() {
              _enrolledClassIds.add(c.id);
              _enrollmentConfirmed = true;
            });
            _soon(context, "Payment received — you're enrolled!");
            _loadDetail();
          case SnapPayOutcome.pending:
            _soon(
              context,
              'Your payment is pending — your enrolment will be confirmed once it clears.',
            );
          case SnapPayOutcome.closed:
            _soon(context, 'Payment was cancelled.');
          case SnapPayOutcome.failed:
            _soon(context, 'Payment failed. Please try again.');
        }
        return;
      }

      // STRIPE: collect a card in-app, confirm the payment, then have the
      // server verify it and grant the enrolment.
      final paid = await _payWithCard(start);
      if (!paid || !mounted) return;

      await Session.instance.runAuthed(
        (t) => _api.confirmEnroll(t, c.id, start.paymentIntentId!),
      );
      if (!mounted) return;
      setState(() {
        _enrolledClassIds.add(c.id);
        _enrollmentConfirmed = true;
      });
      _soon(context, "Payment received — you're enrolled!");
      _loadDetail();
    } on CourseApiException catch (e) {
      if (mounted) _soon(context, e.message);
    } catch (_) {
      if (mounted) _soon(context, 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _busyClassId = null);
    }
  }

  /// Gateway for this course: a single price goes straight to that gateway;
  /// both prices ask the student to choose. Null = picker dismissed.
  Future<String?> _pickGateway() async {
    final course = widget.course;
    final hasUsd = course.priceCents != null && course.priceCents! > 0;
    final hasIdr = course.priceCentsIdr != null && course.priceCentsIdr! > 0;
    if (hasUsd && !hasIdr) return 'stripe';
    if (hasIdr && !hasUsd) return 'midtrans';
    if (!hasUsd && !hasIdr) return 'stripe'; // free — server enrols directly
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Choose a payment method'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: const Text('Card'),
              subtitle: Text(course.priceLabel ?? ''),
              onTap: () => Navigator.of(context).pop('stripe'),
            ),
            ListTile(
              title: const Text('Midtrans'),
              subtitle: Text(course.priceLabelIdr ?? ''),
              onTap: () => Navigator.of(context).pop('midtrans'),
            ),
          ],
        ),
      ),
    );
  }

  /// Pay a Midtrans intent: Snap popup on web, payment-page redirect on other
  /// platforms (the enrolment is then confirmed by the webhook once paid).
  Future<SnapPayOutcome> _payWithMidtrans(EnrollStart start) async {
    final token = start.snapToken;
    final clientKey = start.clientKey;
    if (token == null || token.isEmpty) {
      _soon(context, 'Payments are not set up on the server yet.');
      return SnapPayOutcome.failed;
    }
    if (!kIsWeb) {
      final url = start.redirectUrl;
      if (url != null && url.isNotEmpty) {
        openLink(url);
        return SnapPayOutcome.pending;
      }
      _soon(context, 'Payments are not set up on the server yet.');
      return SnapPayOutcome.failed;
    }
    if (clientKey == null || clientKey.isEmpty) {
      _soon(context, 'Payments are not set up on the server yet.');
      return SnapPayOutcome.failed;
    }
    try {
      return await payWithMidtrans(snapToken: token, clientKey: clientKey);
    } catch (_) {
      _soon(context, 'Could not open the payment page. Please try again.');
      return SnapPayOutcome.failed;
    }
  }

  // Present an in-app Stripe card sheet for [start]; true if the payment
  // succeeded. Card errors are surfaced inside the sheet.
  Future<bool> _payWithCard(EnrollStart start) async {
    final pk = start.publishableKey;
    final secret = start.clientSecret;
    if (pk == null || pk.isEmpty || secret == null || secret.isEmpty) {
      _soon(context, 'Payments are not set up on the server yet.');
      return false;
    }

    Stripe.publishableKey = pk;
    try {
      await Stripe.instance.applySettings();
    } catch (_) {}
    if (!mounted) return false;

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      barrierColor: Colors.black.withValues(alpha: 0.45),
      builder: (_) => _CardPaymentSheet(
        clientSecret: secret,
        amountLabel: start.amountLabel ?? '',
        courseTitle: widget.course.title,
      ),
    );
    return ok == true;
  }

  Future<void> _leave(CourseClass c) async {
    setState(() => _busyClassId = c.id);
    try {
      await Session.instance.runAuthed((t) => _api.unenroll(t, c.id));
      if (!mounted) return;
      setState(() {
        _enrolledClassIds.remove(c.id);
        if (_enrolledClassIds.isEmpty) _enrollmentConfirmed = false;
      });
      _soon(context, 'You left this session.');
      _loadDetail();
    } on CourseApiException catch (e) {
      if (mounted) _soon(context, e.message);
    } catch (_) {
      if (mounted) _soon(context, 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _busyClassId = null);
    }
  }

  Future<void> _confirmLeave(CourseClass c) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Leave this class?'),
        content: const Text(
          'Your enrollment will be removed. A paid enrollment is not automatically refunded.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep enrollment'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Leave class'),
          ),
        ],
      ),
    );
    if (confirmed == true && mounted) await _leave(c);
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.course;
    final visual = _industryVisual(c.primaryIndustry);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Course details'),
        leading: IconButton(
          tooltip: widget.returnTo == null
              ? 'Back to course catalog'
              : learningReturnLabel(widget.returnTo),
          icon: const Icon(Icons.arrow_back),
          onPressed: _back,
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _hero(c, visual),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if ((_detail?.skillTags ?? c.skillTags).isNotEmpty) ...[
                      Text(
                        'Skills you will learn',
                        style: Theme.of(context).textTheme.titleSmall,
                      ),
                      const SizedBox(height: 8),
                      Wrap(
                        key: const ValueKey('course-skill-tags'),
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          for (final tag in _detail?.skillTags ?? c.skillTags)
                            Chip(label: Text(tag)),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                    if (c.industries.isNotEmpty)
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final name in c.industries)
                            _TagPill(
                              _industryVisual(name).short,
                              fg: _industryVisual(name).iconColor,
                              bg: _industryVisual(name).tint,
                            ),
                        ],
                      ),
                    const SizedBox(height: 14),
                    Text(
                      c.title,
                      style: GoogleFonts.poppins(
                        fontSize: 24,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                      ),
                    ),
                    if (c.section != null) ...[
                      const SizedBox(height: 12),
                      _metaItem(Icons.category_outlined, c.section!),
                    ],
                    const SizedBox(height: 8),
                    _metaItem(
                      Icons.sell_outlined,
                      c.isFree ? 'Free' : (c.priceLabel ?? ''),
                    ),
                    if (c.summary.trim().isNotEmpty) ...[
                      const SizedBox(height: 22),
                      _section('About this course'),
                      const SizedBox(height: 10),
                      Text(c.summary, style: _lead(context)),
                    ],
                    const SizedBox(height: 26),
                    if (_detail?.hasCurriculum ?? c.hasCurriculum) ...[
                      _section('Self-paced learning'),
                      const SizedBox(height: 10),
                      const Text(
                        'Structured reading, guided practice and a knowledge check. Your lesson progress is saved to your account.',
                      ),
                      const SizedBox(height: 14),
                      _curriculumOverview(),
                    ],
                    if (!(_detail?.hasCurriculum ?? c.hasCurriculum) ||
                        !c.isFree) ...[
                      const SizedBox(height: 20),
                      Container(
                        key: _sessionsKey,
                        child: _section('Enrollment options'),
                      ),
                      const SizedBox(height: 12),
                      _sessions(),
                    ],
                    if (!(_detail?.hasCurriculum ?? c.hasCurriculum) &&
                        (_enrollmentConfirmed ||
                            _enrolledClassIds.isNotEmpty)) ...[
                      const SizedBox(height: 24),
                      _infoBox(
                        Icons.check_circle_outline,
                        'You are enrolled. This class is also available in My Courses.',
                      ),
                      const SizedBox(height: 16),
                      _learningMaterials(),
                    ],
                    if (widget.returnLabel != null) ...[
                      const SizedBox(height: 16),
                      OutlinedButton.icon(
                        key: const ValueKey('return-from-course'),
                        onPressed: _back,
                        icon: const Icon(Icons.arrow_back_rounded),
                        label: Text(widget.returnLabel!),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
      bottomNavigationBar: (_detail?.hasCurriculum ?? c.hasCurriculum)
          ? _learningAction()
          : null,
    );
  }

  void _back() {
    if (Navigator.of(context).canPop()) {
      Navigator.pop(context);
    } else {
      returnFromLearning(
        context,
        widget.returnTo ?? '/dashboard?view=career&tab=learning-catalog',
      );
    }
  }

  Widget _curriculumOverview() {
    if (_detailError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_detailError!),
          TextButton(
            onPressed: () => _loadDetail(initial: true),
            child: const Text('Retry course details'),
          ),
        ],
      );
    }
    return FutureBuilder<Map<String, dynamic>>(
      future: _study,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const LinearProgressIndicator();
        }
        if (snapshot.hasError) {
          return TextButton(
            onPressed: () => _loadDetail(initial: true),
            child: const Text('Retry curriculum'),
          );
        }
        final lessons = snapshot.data?['lessons'] as List? ?? [];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < lessons.length; i++) ...[
              if (i == 0 ||
                  lessons[i]['module_title'] != lessons[i - 1]['module_title'])
                Padding(
                  padding: const EdgeInsets.only(top: 12, bottom: 8),
                  child: Text(
                    lessons[i]['module_title'] as String,
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  lessons[i]['kind'] == 'quiz'
                      ? Icons.fact_check_outlined
                      : Icons.menu_book_outlined,
                ),
                title: Text(lessons[i]['title'] as String),
                subtitle: Text(
                  lessons[i]['kind'] == 'quiz'
                      ? 'Knowledge check'
                      : 'Reading & practice',
                ),
              ),
            ],
          ],
        );
      },
    );
  }

  Widget _learningAction() => SafeArea(
    top: false,
    child: Container(
      padding: const EdgeInsets.all(16),
      decoration: const BoxDecoration(
        color: AppColors.surface,
        border: Border(top: BorderSide(color: AppColors.border)),
      ),
      child: FutureBuilder<Map<String, dynamic>>(
        future: _study,
        builder: (context, snapshot) {
          final enrolled = snapshot.data?['enrolled'] == true;
          final completed = snapshot.data?['progress'] == 100;
          final needsCheckout =
              !widget.course.isFree && !enrolled && _enrolledClassIds.isEmpty;
          return Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 960),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const ValueKey('open-course-curriculum'),
                  onPressed: _loadingDetail || _detail == null
                      ? null
                      : () async {
                          if (needsCheckout) {
                            final target = _sessionsKey.currentContext;
                            if (target != null) {
                              await Scrollable.ensureVisible(target);
                            }
                            return;
                          }
                          await Navigator.of(context).pushNamed(
                            Uri(
                              path:
                                  '/learn/${Uri.encodeComponent(widget.course.id)}',
                              queryParameters: {
                                if (widget.returnTo != null)
                                  'return_to': widget.returnTo!,
                              },
                            ).toString(),
                          );
                          if (mounted) await _loadDetail();
                        },
                  icon: const Icon(Icons.play_arrow_rounded),
                  label: Text(
                    needsCheckout
                        ? 'View enrollment options'
                        : completed
                        ? 'View course results'
                        : enrolled
                        ? 'Continue learning'
                        : 'Start learning',
                  ),
                ),
              ),
            ),
          );
        },
      ),
    ),
  );

  // ---- Sessions (classes) + enrol --------------------------------------
  Widget _sessions() {
    if (_loadingDetail) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              valueColor: AlwaysStoppedAnimation(AppColors.brandBlue),
            ),
          ),
        ),
      );
    }
    if (_detailError != null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(_detailError!, style: _lead(context).copyWith(fontSize: 14)),
          const SizedBox(height: 12),
          _PillButton(
            'Try again',
            kind: _BtnKind.ghost,
            trailing: Icons.refresh,
            onPressed: () => _loadDetail(initial: true),
          ),
        ],
      );
    }
    final classes = _detail?.classes ?? const [];
    if (classes.isEmpty) {
      return _infoBox(
        Icons.event_busy_outlined,
        'No sessions scheduled yet — check back soon.',
      );
    }
    return Column(children: [for (final c in classes) _classRow(c)]);
  }

  Widget _learningMaterials() {
    final all = [
      ...?_detail?.materials,
      for (final c in _detail?.classes ?? <CourseClass>[]) ...c.materials,
    ];
    final unique = {for (final material in all) material.id: material}.values;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _section('Learning materials'),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const ValueKey('course-askai'),
            onPressed: () => openAskai(
              context,
              mode: 'learning',
              courseId: widget.course.id,
            ),
            icon: const Icon(Icons.auto_awesome_outlined),
            label: const Text('Ask JosJob about these materials'),
          ),
        ),
        const SizedBox(height: 10),
        if (unique.isEmpty)
          const Text(
            'Your instructor has not published materials yet. Check back here for updates.',
          ),
        for (final material in unique)
          TextButton.icon(
            key: ValueKey('course-material-${material.id}'),
            onPressed: () => openLink(material.url),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: Text(material.title),
          ),
      ],
    );
  }

  Widget _classRow(CourseClass c) {
    final enrolled = _enrolledClassIds.contains(c.id);
    final busy = _busyClassId == c.id;
    final title = c.title.isEmpty ? 'Session' : c.title;

    final subtitleBits = <String>[
      c.scheduleLabel,
      if (c.seatsLeft != null)
        (c.isFull ? 'Full' : '${c.seatsLeft} seats left'),
      if (c.instructorName != null) 'with ${c.instructorName}',
    ];

    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: enrolled ? AppColors.iconGreen : AppColors.border,
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: AppColors.tintBlue,
              borderRadius: BorderRadius.circular(12),
            ),
            child: const Icon(
              Icons.event_outlined,
              color: AppColors.iconBlue,
              size: 21,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  subtitleBits.join(' · '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.poppins(
                    fontSize: 12.5,
                    color: AppColors.body,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          _classAction(c, enrolled: enrolled, busy: busy),
        ],
      ),
    );
  }

  Widget _classAction(
    CourseClass c, {
    required bool enrolled,
    required bool busy,
  }) {
    if (busy) {
      return const SizedBox(
        width: 24,
        height: 24,
        child: CircularProgressIndicator(
          strokeWidth: 2.5,
          valueColor: AlwaysStoppedAnimation(AppColors.brandBlue),
        ),
      );
    }
    if (enrolled) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.check_circle,
                size: 18,
                color: AppColors.iconGreen,
              ),
              const SizedBox(width: 5),
              Text(
                'Enrolled',
                style: GoogleFonts.poppins(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: AppColors.iconGreen,
                ),
              ),
            ],
          ),
          TextButton(
            onPressed: () => _confirmLeave(c),
            child: const Text('Leave class'),
          ),
        ],
      );
    }
    if (c.isFull) {
      return Text(
        'Full',
        style: GoogleFonts.poppins(
          fontSize: 13,
          fontWeight: FontWeight.w700,
          color: AppColors.body,
        ),
      );
    }
    final label = widget.course.isFree
        ? 'Enrol'
        : 'Enrol · ${widget.course.priceLabel}';
    return _PillButton(
      label,
      kind: _BtnKind.dense,
      onPressed: () => _enroll(c),
    );
  }

  Widget _infoBox(IconData icon, String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 22),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Icon(icon, size: 30, color: AppColors.iconBlue),
          const SizedBox(height: 10),
          Text(
            text,
            textAlign: TextAlign.center,
            style: _lead(context).copyWith(fontSize: 13.5),
          ),
        ],
      ),
    );
  }

  // ---- Hero band --------------------------------------------------------
  Widget _hero(_Course c, _IndustryVisual visual) {
    return SizedBox(
      height: 176,
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: Stack(
          children: [
            Positioned.fill(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      visual.tint,
                      visual.gradEnd.withValues(alpha: 0.85),
                    ],
                  ),
                ),
              ),
            ),
            Positioned(
              right: -12,
              bottom: -18,
              child: Icon(
                visual.icon,
                size: 150,
                color: Colors.white.withValues(alpha: 0.18),
              ),
            ),
            Positioned(
              left: 16,
              top: 16,
              child: Container(
                width: 52,
                height: 52,
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(visual.icon, color: visual.iconColor, size: 28),
              ),
            ),
            Positioned(
              right: 6,
              top: 6,
              child: Row(
                children: [
                  _circleButton(
                    icon: _saved ? Icons.bookmark : Icons.bookmark_border,
                    color: _saved ? AppColors.brandBlue : AppColors.navy,
                    tooltip: _saved ? 'Remove from saved' : 'Save course',
                    onTap: _toggleSaved,
                  ),
                ],
              ),
            ),
            if (c.section != null)
              Positioned(
                left: 16,
                right: 16,
                bottom: 14,
                child: Row(
                  children: [
                    Flexible(
                      child: _BandBadge(
                        icon: Icons.category_outlined,
                        label: c.section!,
                        bg: AppColors.surface,
                        fg: AppColors.navy,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _circleButton({
    required IconData icon,
    required Color color,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return IconButton(
      onPressed: onTap,
      tooltip: tooltip,
      icon: Icon(icon, color: color, size: 22),
      style: IconButton.styleFrom(
        backgroundColor: Colors.white.withValues(alpha: 0.92),
        minimumSize: const Size(40, 40),
      ),
    );
  }

  Widget _metaItem(IconData icon, String text) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: AppColors.body),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            style: GoogleFonts.poppins(
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
              color: AppColors.body,
            ),
          ),
        ),
      ],
    );
  }

  Widget _section(String title) {
    return Semantics(
      header: true,
      child: Text(
        title,
        style: GoogleFonts.poppins(
          fontSize: 17,
          fontWeight: FontWeight.w700,
          color: AppColors.navy,
        ),
      ),
    );
  }
}

// =========================================================================
// In-app Stripe card entry (Stripe Elements iframe on web). Confirms the
// PaymentIntent with the entered card and pops `true` on success. Card errors
// are surfaced via a snackbar; the caller then finalises the enrolment.
// =========================================================================
class _CardPaymentSheet extends StatefulWidget {
  final String clientSecret;
  final String amountLabel;
  final String courseTitle;
  const _CardPaymentSheet({
    required this.clientSecret,
    required this.amountLabel,
    required this.courseTitle,
  });

  @override
  State<_CardPaymentSheet> createState() => _CardPaymentSheetState();
}

class _CardPaymentSheetState extends State<_CardPaymentSheet> {
  final CardEditController _cardCtrl = CardEditController();
  bool _paying = false;

  @override
  void dispose() {
    _cardCtrl.dispose();
    super.dispose();
  }

  Future<void> _pay() async {
    setState(() => _paying = true);
    try {
      final intent = await Stripe.instance.confirmPayment(
        paymentIntentClientSecret: widget.clientSecret,
        data: PaymentMethodParams.card(paymentMethodData: PaymentMethodData()),
      );
      if (!mounted) return;
      if (intent.status == PaymentIntentsStatus.Succeeded) {
        Navigator.of(context).pop(true);
      } else {
        _soon(context, 'Payment ${intent.status.name}. Please try again.');
        setState(() => _paying = false);
      }
    } on StripeException catch (e) {
      if (mounted) {
        _soon(context, e.error.localizedMessage ?? 'Payment failed.');
        setState(() => _paying = false);
      }
    } catch (_) {
      if (mounted) {
        _soon(context, 'Payment failed. Please try again.');
        setState(() => _paying = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: Container(
        decoration: const BoxDecoration(
          color: AppColors.bg,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const _SheetGrabber(),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Pay for ${widget.courseTitle}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.poppins(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: AppColors.navy,
                          ),
                        ),
                      ),
                      IconButton(
                        onPressed: _paying
                            ? null
                            : () => Navigator.of(context).pop(false),
                        icon: const Icon(Icons.close, color: AppColors.ink),
                        tooltip: 'Cancel',
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    'Enter your card to complete enrolment.',
                    style: GoogleFonts.poppins(
                      fontSize: 13.5,
                      color: AppColors.body,
                    ),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(height: 56, child: CardField(controller: _cardCtrl)),
                  const SizedBox(height: 14),
                  _payButton(),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      const Icon(
                        Icons.lock_outline,
                        size: 13,
                        color: AppColors.body,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        'Secured by Stripe',
                        style: GoogleFonts.poppins(
                          fontSize: 12,
                          color: AppColors.body,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _payButton() {
    return SizedBox(
      width: double.infinity,
      child: Material(
        color: AppColors.brandBlue,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: _paying ? null : _pay,
          child: Container(
            height: 50,
            alignment: Alignment.center,
            child: _paying
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.5,
                      valueColor: AlwaysStoppedAnimation(Colors.white),
                    ),
                  )
                : Text(
                    widget.amountLabel.isEmpty
                        ? 'Pay now'
                        : 'Pay ${widget.amountLabel}',
                    style: GoogleFonts.poppins(
                      color: Colors.white,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// The little drag handle at the top of a bottom sheet.
class _SheetGrabber extends StatelessWidget {
  const _SheetGrabber();

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 12, bottom: 4),
      child: Center(
        child: Container(
          width: 44,
          height: 4,
          decoration: BoxDecoration(
            color: AppColors.border,
            borderRadius: BorderRadius.circular(100),
          ),
        ),
      ),
    );
  }
}
