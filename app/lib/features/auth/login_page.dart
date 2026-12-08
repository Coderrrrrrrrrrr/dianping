import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/models.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';

class LoginPage extends ConsumerStatefulWidget {
  const LoginPage({super.key});

  @override
  ConsumerState<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends ConsumerState<LoginPage> {
  final _formKey = GlobalKey<FormState>();
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _realName = TextEditingController();
  final _phone = TextEditingController();
  final _wechat = TextEditingController();
  bool _registering = false;
  bool _obscure = true;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_username, _password, _realName, _phone, _wechat]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    final api = ref.read(apiServiceProvider);
    try {
      final Map<String, dynamic> tokens;
      if (_registering) {
        tokens = await api.register(
          username: _username.text.trim(),
          password: _password.text,
          realName: _realName.text.trim(),
          phone: _phone.text.trim(),
          wechat: _wechat.text.trim(),
        );
      } else {
        tokens = await api.login(_username.text.trim(), _password.text);
      }
      final user = User.fromJson(tokens['user'] as Map<String, dynamic>);
      await ref.read(authControllerProvider.notifier).setTokens(tokens['access_token'] as String, tokens['refresh_token'] as String, user: user);
      if (!mounted) return;
      context.go('/home');
    } catch (e) {
      if (mounted) toast(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final logo = Image.asset('assets/icon/brand.png', width: 88, height: 88);
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: ClipRRect(borderRadius: BorderRadius.circular(20), child: logo)),
                  const SizedBox(height: 14),
                  const Text('小众点评', textAlign: TextAlign.center, style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800, color: XZColors.ink)),
                  const SizedBox(height: 4),
                  Text('朋友之间的真实探店 · AI 帮你打分', textAlign: TextAlign.center, style: TextStyle(color: Colors.grey.shade600, fontSize: 13)),
                  const SizedBox(height: 26),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(value: false, label: Text('登录')),
                      ButtonSegment(value: true, label: Text('注册')),
                    ],
                    selected: {_registering},
                    onSelectionChanged: (s) => setState(() => _registering = s.first),
                    showSelectedIcon: false,
                  ),
                  const SizedBox(height: 18),
                  TextFormField(
                    controller: _username,
                    decoration: const InputDecoration(hintText: '用户名（3～20 个字母、数字或汉字）', prefixIcon: Icon(Icons.account_circle_outlined)),
                    textInputAction: TextInputAction.next,
                    validator: (v) => (v == null || v.trim().length < 3) ? '用户名至少 3 个字符' : null,
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _password,
                    obscureText: _obscure,
                    decoration: InputDecoration(
                      hintText: '密码（至少 6 位）',
                      prefixIcon: const Icon(Icons.lock_outline),
                      suffixIcon: IconButton(icon: Icon(_obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined), onPressed: () => setState(() => _obscure = !_obscure)),
                    ),
                    onFieldSubmitted: (_) => _registering ? null : _submit(),
                    validator: (v) => (v == null || v.length < 6) ? '密码至少 6 位' : null,
                  ),
                  if (_registering) ...[
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _realName,
                      decoration: const InputDecoration(hintText: '真实姓名（必填，仅管理员可见）', prefixIcon: Icon(Icons.badge_outlined)),
                      validator: (v) => (v == null || v.trim().isEmpty) ? '请填写真实姓名' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _phone,
                      keyboardType: TextInputType.phone,
                      decoration: const InputDecoration(hintText: '手机号（选填，仅管理员可见）', prefixIcon: Icon(Icons.phone_outlined)),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _wechat,
                      decoration: const InputDecoration(hintText: '微信号（选填，仅管理员可见）', prefixIcon: Icon(Icons.chat_outlined)),
                    ),
                    const SizedBox(height: 8),
                    Text('真实姓名、手机、微信只有管理员能在后台看到，其他用户看不到。', style: TextStyle(fontSize: 12, color: Colors.grey.shade600)),
                  ],
                  const SizedBox(height: 22),
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: _busy
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : Text(_registering ? '注册并登录' : '登录'),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
