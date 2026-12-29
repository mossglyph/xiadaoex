import 'package:http/http.dart' as http;

/// 网页版的网络请求由浏览器发出，浏览器自己走系统代理，
/// 这里不需要也不能再指定代理。
http.Client createSystemProxyClient() => http.Client();
