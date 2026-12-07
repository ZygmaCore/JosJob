part of '../jobs_page.dart';

class _JobDetailPage extends StatefulWidget {
  final String jobId;
  final JobsApi api;
  final JobAuthorizer authorize;
  final List<JobOrganization> organizations;
  final bool applyOnOpen;
  const _JobDetailPage({
    required this.jobId,
    required this.api,
    required this.authorize,
    required this.organizations,
    this.applyOnOpen = false,
  });
  @override
  State<_JobDetailPage> createState() => _JobDetailPageState();
}

class _JobDetailPageState extends State<_JobDetailPage> {
  late Future<JobListing> _job = _fetch();
  bool _deleting = false;
  bool _offeredApplication = false;
  Future<JobListing> _fetch() =>
      widget.authorize((token) => widget.api.get(token, widget.jobId));

  void _apply(JobListing job) {
    if (job.applicationId != null) {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: RouteSettings(name: '/applications/${job.applicationId}'),
          builder: (_) => ApplicationDetailPage(
            applicationId: job.applicationId!,
            authorize: widget.authorize,
          ),
        ),
      );
      return;
    }
    if (!Session.instance.isSignedIn) {
      AuthContinuation.remember('/jobs/${Uri.encodeComponent(job.id)}?apply=1');
      Navigator.of(context).pushNamed('/login');
      return;
    }
    Navigator.of(context)
        .push(
          MaterialPageRoute<void>(
            settings: RouteSettings(
              name: '/jobs/${Uri.encodeComponent(job.id)}?apply=1',
            ),
            builder: (_) => ApplyPage(job: job, authorize: widget.authorize),
          ),
        )
        .then((_) {
          if (mounted) setState(() => _job = _fetch());
        });
  }

  Future<void> _edit(JobListing job) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => _JobEditor(
          api: widget.api,
          authorize: widget.authorize,
          organizations: widget.organizations.isEmpty
              ? [
                  JobOrganization(
                    id: job.organizationId,
                    name: job.company,
                    canPost: false,
                    canManage: job.canManage,
                  ),
                ]
              : widget.organizations,
          job: job,
        ),
      ),
    );
    if (saved == true && mounted) setState(() => _job = _fetch());
  }

  Future<void> _delete(JobListing job) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete this listing?'),
        content: Text('“${job.title}” will be permanently removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      await widget.authorize((token) => widget.api.delete(token, job.id));
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _deleting = false);
      _demo(context, e.toString());
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppColors.bg,
    appBar: AppBar(title: const Text('Role details')),
    body: FutureBuilder<JobListing>(
      future: _job,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    snapshot.error.toString(),
                    key: const ValueKey('job-detail-error'),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _job = _fetch()),
                    child: const Text('Try again'),
                  ),
                ],
              ),
            ),
          );
        }
        final job = snapshot.data!;
        if (widget.applyOnOpen &&
            !_offeredApplication &&
            Session.instance.isSignedIn &&
            !job.canManage) {
          _offeredApplication = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _apply(job);
          });
        }
        return SafeArea(
          child: SingleChildScrollView(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    key: const ValueKey('job-detail'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _HeaderCard(job),
                      const SizedBox(height: 24),
                      _DetailSection(
                        'About the role',
                        child: Text(
                          _wrapLongWords(job.description),
                          softWrap: true,
                          style: GoogleFonts.poppins(
                            fontSize: 14.5,
                            height: 1.7,
                            color: AppColors.body,
                          ),
                        ),
                      ),
                      if (job.highlights.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        _DetailSection(
                          'What you’ll do',
                          child: _BulletList(job.highlights),
                        ),
                      ],
                      if (job.requirements.isNotEmpty) ...[
                        const SizedBox(height: 24),
                        _DetailSection(
                          'Skills you’ll need',
                          child: _BulletList(job.requirements),
                        ),
                      ],
                      if (!job.canManage && job.relevanceLabel != null) ...[
                        const SizedBox(height: 24),
                        _DetailSection(
                          'Your skill fit',
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                job.relevanceLabel!,
                                key: const ValueKey('job-skill-fit'),
                              ),
                              if (job.matchedSkills.isNotEmpty)
                                Text(
                                  'Found in your CV: ${job.matchedSkills.join(', ')}',
                                ),
                              const SizedBox(height: 8),
                              Text(
                                job.missingSkills.isEmpty
                                    ? 'All listed skills were found in your saved CV profile.'
                                    : 'Skills to build: ${job.missingSkills.join(', ')}. You can still apply and explore relevant courses on the next step.',
                              ),
                            ],
                          ),
                        ),
                      ],
                      const SizedBox(height: 24),
                      if (job.status == 'active') ...[
                        OutlinedButton.icon(
                          key: const ValueKey('job-askai'),
                          onPressed: () => openAskai(context, jobId: job.id),
                          icon: const Icon(Icons.auto_awesome_outlined),
                          label: const Text('Ask JosJob about this role'),
                        ),
                        const SizedBox(height: 12),
                      ],
                      if (job.canManage)
                        Wrap(
                          spacing: 12,
                          children: [
                            FilledButton.icon(
                              key: const ValueKey('edit-job'),
                              onPressed: _deleting ? null : () => _edit(job),
                              icon: const Icon(Icons.edit_outlined),
                              label: const Text('Edit listing'),
                            ),
                            OutlinedButton.icon(
                              key: const ValueKey('review-job-applications'),
                              onPressed: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  settings: RouteSettings(
                                    name:
                                        '/applications?scope=hiring&job_id=${Uri.encodeComponent(job.id)}',
                                  ),
                                  builder: (_) => ApplicationsPage(
                                    hiring: true,
                                    jobId: job.id,
                                  ),
                                ),
                              ),
                              icon: const Icon(Icons.people_outline),
                              label: const Text('Review applicants'),
                            ),
                            OutlinedButton.icon(
                              key: const ValueKey('delete-job'),
                              onPressed: _deleting ? null : () => _delete(job),
                              icon: const Icon(Icons.delete_outline),
                              label: Text(
                                _deleting ? 'Deleting…' : 'Delete listing',
                              ),
                            ),
                          ],
                        )
                      else
                        FilledButton.icon(
                          key: const ValueKey('apply-for-job'),
                          onPressed:
                              job.status == 'active' ||
                                  job.applicationId != null
                              ? () => _apply(job)
                              : null,
                          icon: const Icon(Icons.send_outlined),
                          label: Text(
                            job.applicationId != null
                                ? 'View my application'
                                : Session.instance.isSignedIn
                                ? 'Apply for this role'
                                : 'Sign in to apply',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    ),
  );
}

// Header card with the role identity + meta.
class _HeaderCard extends StatelessWidget {
  final JobListing job;
  const _HeaderCard(this.job);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.border),
        boxShadow: const [_cardShadow],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CompanyAvatar(job.company, size: 48),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      job.title,
                      style: GoogleFonts.poppins(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: AppColors.navy,
                        height: 1.2,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      job.company,
                      style: GoogleFonts.poppins(
                        fontSize: 14,
                        color: AppColors.body,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              if (job.synthetic) const _JobBadge('Synthetic demo'),
              if (job.status != 'active') _JobBadge(job.status),
            ],
          ),
          const SizedBox(height: 18),
          Wrap(
            spacing: 18,
            runSpacing: 10,
            children: [
              _meta(Icons.place_outlined, job.location),
              _meta(
                Icons.schedule_outlined,
                AppFormats.label(job.employmentType),
              ),
              _meta(
                Icons.business_center_outlined,
                AppFormats.label(job.workMode),
              ),
              _meta(Icons.payments_outlined, job.salaryLabel),
            ],
          ),
        ],
      ),
    );
  }

  Widget _meta(IconData icon, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: AppColors.iconBlue),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            _wrapLongWords(label),
            softWrap: true,
            style: GoogleFonts.poppins(
              fontSize: 13,
              fontWeight: FontWeight.w500,
              color: AppColors.ink,
            ),
          ),
        ),
      ],
    );
  }
}

// A titled content block.
class _DetailSection extends StatelessWidget {
  final String title;
  final Widget child;
  const _DetailSection(this.title, {required this.child});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: GoogleFonts.poppins(
            fontSize: 16,
            fontWeight: FontWeight.w700,
            color: AppColors.navy,
          ),
        ),
        const SizedBox(height: 12),
        child,
      ],
    );
  }
}

// A tick-marked bullet list.
class _BulletList extends StatelessWidget {
  final List<String> items;
  const _BulletList(this.items);

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final item in items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Icon(
                    Icons.check_circle_outline,
                    size: 18,
                    color: AppColors.iconGreen,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    item,
                    style: GoogleFonts.poppins(
                      fontSize: 14,
                      height: 1.5,
                      color: AppColors.body,
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
