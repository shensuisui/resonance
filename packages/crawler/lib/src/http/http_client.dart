import 'package:core/core.dart';
import 'package:dio/dio.dart' as dio;

/// HTTP 响应
class HttpResponse {
  final dynamic data;
  final String rawData;
  final int statusCode;
  final String responseType;
  /// 重定向 URL（当 followRedirects=false 且返回 302 时有值）
  final String? redirectUrl;

  const HttpResponse({
    required this.data,
    required this.rawData,
    required this.statusCode,
    this.responseType = 'json',
    this.redirectUrl,
  });
}

/// 实例级 Cookie 管理器
///
/// 挂载在 Dio interceptor 上，自动捕获响应的 Set-Cookie 并在后续请求中回传。
/// 每个 HttpClient 实例持有独立的 _CookieInterceptor，确保不同规则源之间 cookie 隔离。
class _CookieInterceptor extends dio.Interceptor {
  /// cookie 存储：name → value
  final Map<String, String> _cookies = {};

  @override
  void onResponse(dio.Response response, dio.ResponseInterceptorHandler handler) {
    // 捕获 Set-Cookie 头，提取 name=value 存入
    final setCookies = response.headers['set-cookie'];
    if (setCookies != null) {
      for (final raw in setCookies) {
        // Set-Cookie 格式: name=value; Path=/; ...
        final pair = raw.split(';').first.trim();
        final eq = pair.indexOf('=');
        if (eq > 0) {
          final name = pair.substring(0, eq).trim();
          final value = pair.substring(eq + 1).trim();
          _cookies[name] = value;
        }
      }
    }
    handler.next(response);
  }

  @override
  void onRequest(
      dio.RequestOptions options, dio.RequestInterceptorHandler handler) {
    // 将已存 cookie 注入请求头
    if (_cookies.isNotEmpty) {
      final existing = options.headers['cookie'] as String? ?? '';
      final cookieStr = _cookies.entries
          .map((e) => '${e.key}=${e.value}')
          .join('; ');
      options.headers['cookie'] =
          existing.isEmpty ? cookieStr : '$existing; $cookieStr';
    }
    handler.next(options);
  }

  /// 清除所有 cookie（用于缓存失效时重置）
  void clear() => _cookies.clear();
}

/// HTTP 客户端封装
///
/// 单请求超时默认跟随 [SourceRuntimeConfig.remoteTimeout]：
/// 未显式传 [timeout] 的实例在每次 [get]/[post] 前同步全局值，
/// 保证「改全局超时 → 下一次请求立即生效」；
/// 显式传了 [timeout] 的实例保持自己的固定值，不跟全局变
/// （例如调用方有更严格的单请求预算）。
class HttpClient {
  final dio.Dio _dio;
  final String? _baseUrl;

  /// 显式指定的单请求超时；null 表示跟随全局
  final Duration? _explicitTimeout;

  final _CookieInterceptor _cookieInterceptor = _CookieInterceptor();

  HttpClient({String? baseUrl, Duration? timeout})
      : _baseUrl = baseUrl,
        _explicitTimeout = timeout,
        _dio = dio.Dio(dio.BaseOptions(
          connectTimeout: timeout ?? SourceRuntimeConfig.remoteTimeout,
          receiveTimeout: timeout ?? SourceRuntimeConfig.remoteTimeout,
          validateStatus: (status) => status != null && status < 400,
        )) {
    // 挂载实例级 cookie interceptor，确保 cookie 跨请求持久化且实例间隔离
    _dio.interceptors.add(_cookieInterceptor);
  }

  /// 把全局超时同步到 Dio 的 connect/receive
  ///
  /// 显式传过 timeout 的实例不参与同步；未变化的重复写入也跳过，
  /// 避免每次请求都无谓地改 BaseOptions。
  void _syncGlobalTimeout() {
    if (_explicitTimeout != null) return;
    final budget = SourceRuntimeConfig.remoteTimeout;
    final options = _dio.options;
    if (options.connectTimeout == budget &&
        options.receiveTimeout == budget) {
      return;
    }
    options.connectTimeout = budget;
    options.receiveTimeout = budget;
  }

  /// 清除缓存的 cookie（用于 preflight 缓存失效后重置认证状态）
  void clearCookies() => _cookieInterceptor.clear();

  /// 发送 GET 请求
  /// [followRedirects] 为 false 时，302 响应不跟随，返回 redirectUrl
  Future<HttpResponse> get(
    String url, {
    Map<String, String>? headers,
    String responseType = 'json',
    bool followRedirects = true,
  }) async {
    _syncGlobalTimeout();
    final fullUrl = _baseUrl != null ? '$_baseUrl$url' : url;
    final options = dio.Options(
      headers: headers,
      responseType: _mapResponseType(responseType),
      followRedirects: followRedirects,
      maxRedirects: followRedirects ? 5 : 0,
      validateStatus: (status) {
        // 重定向时不跟随时，3xx 也视为成功
        if (!followRedirects && status != null && status >= 300 && status < 400) {
          return true;
        }
        return status != null && status < 400;
      },
    );
    final response = await _dio.get(fullUrl, options: options);
    return _buildResponse(response, responseType);
  }

  /// 发送 POST 请求
  ///
  /// [body] 为请求体，支持 String（表单/原始文本）或 Map（JSON）
  /// [contentType] 指定 Content-Type，默认 application/x-www-form-urlencoded
  Future<HttpResponse> post(
    String url, {
    Map<String, String>? headers,
    dynamic body,
    String? contentType,
    String responseType = 'json',
    bool followRedirects = true,
  }) async {
    _syncGlobalTimeout();
    final fullUrl = _baseUrl != null ? '$_baseUrl$url' : url;
    final options = dio.Options(
      headers: headers,
      responseType: _mapResponseType(responseType),
      contentType:
          contentType ?? 'application/x-www-form-urlencoded',
      followRedirects: followRedirects,
      maxRedirects: followRedirects ? 5 : 0,
      validateStatus: (status) {
        if (!followRedirects && status != null && status >= 300 && status < 400) {
          return true;
        }
        return status != null && status < 400;
      },
    );
    final response = await _dio.post(fullUrl, data: body, options: options);
    return _buildResponse(response, responseType);
  }

  dio.ResponseType _mapResponseType(String type) {
    switch (type) {
      case 'text':
      case 'html':
        return dio.ResponseType.plain;
      case 'json':
      default:
        return dio.ResponseType.json;
    }
  }

  HttpResponse _buildResponse(dio.Response response, String responseType) {
    final rawData = response.data is String ? response.data : response.toString();
    // 捕获重定向 URL（302/301 响应的 Location header）
    String? redirectUrl;
    final statusCode = response.statusCode ?? 0;
    if (statusCode >= 300 && statusCode < 400) {
      final location = response.headers.value('location');
      if (location != null) {
        redirectUrl = location;
      }
    }
    return HttpResponse(
      data: response.data,
      rawData: rawData,
      statusCode: statusCode,
      responseType: responseType,
      redirectUrl: redirectUrl,
    );
  }

  /// 替换 URL 中的占位符 {key} -> value
  static String resolveUrl(String url, Map<String, String> placeholders) {
    var result = url;
    for (final entry in placeholders.entries) {
      result = result.replaceAll('{${entry.key}}', entry.value);
    }
    return result;
  }

  /// 释放资源
  void dispose() {
    _dio.close();
  }
}