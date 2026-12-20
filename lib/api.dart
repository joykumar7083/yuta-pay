import 'dart:convert';
import 'package:http/http.dart' as http;

class Api {
  String endpoint = '';
  String token = '';
  bool get paired => endpoint.isNotEmpty && token.isNotEmpty;

  Future<Map<String, dynamic>> call(String action,
      [Map<String, String> fields = const {}]) async {
    final res = await http
        .post(Uri.parse(endpoint),
            body: {'action-companion': action, 'token': token, ...fields})
        .timeout(const Duration(seconds: 20));
    final data = jsonDecode(res.body);
    return data is Map<String, dynamic> ? data : {'status': false};
  }

  static bool ok(dynamic v) => v == true || v == 'true' || v == 1;
}
