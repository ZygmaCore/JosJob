import 'workflow_client.dart';

class AskaiCitation {
  final String id, kind, title, excerpt, route;
  AskaiCitation.fromJson(Map<String, dynamic> j)
    : id = j['id'] as String,
      kind = j['kind'] as String,
      title = j['title'] as String,
      excerpt = j['excerpt'] as String,
      route = j['route'] as String;
}

class AskaiAnswer {
  final String status, answer, method, cvContext, answerBasis;
  final List<AskaiCitation> citations, relatedSources;
  AskaiAnswer.fromJson(Map<String, dynamic> j)
    : status = j['status'] as String,
      answer = j['answer'] as String,
      method = j['retrieval_method'] as String,
      cvContext = j['cv_context'] as String,
      answerBasis = j['answer_basis'] as String? ?? 'sources',
      relatedSources = ((j['related_sources'] as List?) ?? [])
          .map((c) => AskaiCitation.fromJson(c as Map<String, dynamic>))
          .toList(),
      citations = (j['citations'] as List)
          .map((c) => AskaiCitation.fromJson(c as Map<String, dynamic>))
          .toList();
}

class AskaiApi extends WorkflowClient {
  AskaiApi({super.client, super.baseUrl})
    : super(timeout: const Duration(seconds: 35));

  Future<AskaiAnswer> ask(
    String token, {
    required String requestId,
    required String question,
    required Map<String, dynamic> context,
    String? clarificationFor,
  }) async => AskaiAnswer.fromJson(
    (await request(
          'POST',
          '/api/askai/questions',
          token,
          data: {
            'request_id': requestId,
            'question': question,
            'context': context,
            'clarification_for': ?clarificationFor,
          },
        ))['data']
        as Map<String, dynamic>,
  );

  Future<String> sourceUrl(String token, String route) async {
    final uri = Uri.parse(route);
    if (uri.hasScheme ||
        uri.hasAuthority ||
        !uri.path.startsWith('/api/askai/sources/')) {
      throw const WorkflowException('This source link is unavailable.');
    }
    final data =
        (await request(
              'GET',
              uri.path,
              token,
              query: uri.queryParameters,
            ))['data']
            as Map<String, dynamic>;
    final url = data['url'] as String;
    if (Uri.tryParse(url)?.scheme != 'https') {
      throw const WorkflowException('This source link is unavailable.');
    }
    return url;
  }
}
