import 'package:dio/dio.dart';

import '../../../core/network/api_error_model.dart';

String paymentApiMessage(Object error) {
  if (error is DioException) {
    final response = error.response;
    final body = response?.data;
    if (response?.statusCode != 401 && body is Map<String, dynamic>) {
      final message = body['message'];
      if (message is String && message.trim().isNotEmpty) return message;
      if (message is List) {
        final details = message.whereType<String>().join(' ');
        if (details.isNotEmpty) return details;
      }
    }
  }
  return ApiErrorModel.fromObject(error).message;
}
