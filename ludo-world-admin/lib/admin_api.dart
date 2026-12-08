import 'package:dio/dio.dart';

const defaultApiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: 'https://ludo-websocket-backend-7rhnb54xmq-ew.a.run.app/api/v1',
);

class AdminApi {
  AdminApi({String? baseUrl})
      : _dio = Dio(
          BaseOptions(
            baseUrl: (baseUrl ?? defaultApiBaseUrl).replaceFirst(
              RegExp(r'/$'),
              '',
            ),
            connectTimeout: const Duration(seconds: 15),
            receiveTimeout: const Duration(seconds: 20),
            headers: const {'Accept': 'application/json'},
          ),
        );

  final Dio _dio;
  String? _token;

  void setToken(String? value) => _token = value;

  Options get _auth => Options(
        headers: {
          if (_token != null) 'Authorization': 'Bearer $_token',
          'Content-Type': 'application/json',
        },
      );

  Future<Map<String, dynamic>> login(String username, String password) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/admin/login',
      data: {'username': username, 'password': password},
      options: _auth,
    );
    return Map<String, dynamic>.from(response.data ?? const {});
  }

  Future<Map<String, dynamic>> stats() async =>
      _map(await _dio.get('/admin/stats', options: _auth));

  Future<Map<String, dynamic>> cloudOverview() async =>
      _map(await _dio.get('/admin/cloud/overview', options: _auth));

  Future<List<Map<String, dynamic>>> players() async =>
      _list(await _dio.get('/admin/online-players', options: _auth));

  Future<List<Map<String, dynamic>>> announcements() async =>
      _list(await _dio.get('/admin/announcements', options: _auth));

  Future<Map<String, dynamic>> announcement(String id) async =>
      _map(await _dio.get('/admin/announcements/$id', options: _auth));

  Future<Map<String, dynamic>> publish(Map<String, dynamic> body) async =>
      _map(await _dio.post('/admin/announcements', data: body, options: _auth));

  Future<Map<String, dynamic>> resend(String id) async =>
      _map(await _dio.post('/admin/announcements/$id/resend', options: _auth));

  Future<Map<String, dynamic>> deactivate(String id) async => _map(
        await _dio.patch(
          '/admin/announcements/$id',
          data: const {'active': false},
          options: _auth,
        ),
      );

  Future<List<Map<String, dynamic>>> feedback() async =>
      _list(await _dio.get('/admin/feedback', options: _auth));

  Future<Map<String, dynamic>> updateFeedback(
    String id,
    Map<String, dynamic> body,
  ) async =>
      _map(await _dio.patch('/admin/feedback/$id', data: body, options: _auth));

  Future<void> deleteFeedback(String id) async {
    await _dio.delete('/admin/feedback/$id', options: _auth);
  }

  Future<List<Map<String, dynamic>>> feedbackMessages(String id) async =>
      _list(await _dio.get('/admin/feedback/$id/messages', options: _auth));

  static List<Map<String, dynamic>> _list(Response<dynamic> response) =>
      (response.data as List? ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList();

  static Map<String, dynamic> _map(Response<dynamic> response) =>
      Map<String, dynamic>.from(response.data as Map? ?? const {});

  static String errorMessage(Object error) {
    if (error is DioException) {
      final data = error.response?.data;
      if (data is Map) {
        for (final key in ['message', 'detail', 'error']) {
          final value = data[key];
          if (value is String && value.isNotEmpty) return value;
        }
      }
      if (error.response?.statusCode == 401) {
        return 'Your session expired. Please sign in again.';
      }
      if (error.response?.statusCode == 429) {
        return 'Too many requests. Wait a moment and try again.';
      }
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.connectionError) {
        return 'Could not reach the server. Check your connection.';
      }
      return 'Request failed${error.response?.statusCode == null ? '' : ' (${error.response!.statusCode})'}.';
    }
    return error.toString();
  }

  static bool isUnauthorized(Object? error) =>
      error is DioException && error.response?.statusCode == 401;
}
