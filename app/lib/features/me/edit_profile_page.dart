import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../core/api.dart';
import '../../core/auth.dart';
import '../../core/providers.dart';
import '../../core/theme.dart';
import '../../core/utils.dart';
import '../../core/widgets.dart';

class EditProfilePage extends ConsumerStatefulWidget {
  const EditProfilePage({super.key});

  @override
  ConsumerState<EditProfilePage> createState() => _EditProfilePageState();
}

class _EditProfilePageState extends ConsumerState<EditProfilePage> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nickname;
  late final TextEditingController _bio;
  late final TextEditingController _realName;
  late final TextEditingController _phone;
  late final TextEditingController _wechat;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final u = ref.read(authControllerProvider).user;
    _nickname = TextEditingController(text: u?.nickname ?? '');
    _bio = TextEditingController(text: u?.bio ?? '');
    _realName = TextEditingController(text: u?.realName ?? '');
    _phone = TextEditingController(text: u?.phone ?? '');
    _wechat = TextEditingController(text: u?.wechat ?? '');
  }

  @override
  void dispose() {
    for (final c in [_nickname, _bio, _realName, _phone, _wechat]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final f = await ImagePicker().pickImage(source: ImageSource.gallery, maxWidth: 800, imageQuality: 85);
    if (f == null) return;
    setState(() => _saving = true);
    try {
      final user = await ref.read(apiServiceProvider).uploadAvatar(f.path);
      await ref.read(authControllerProvider.notifier).setUser(user);
      if (mounted) toast(context, '头像已更新');
    } catch (e) {
      if (mounted) toast(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    try {
      final user = await ref.read(apiServiceProvider).updateProfile(
            nickname: _nickname.text.trim(),
            bio: _bio.text.trim(),
            realName: _realName.text.trim(),
            phone: _phone.text.trim(),
            wechat: _wechat.text.trim(),
          );
      await ref.read(authControllerProvider.notifier).setUser(user);
      if (!mounted) return;
      toast(context, '已保存');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) toast(context, errorMessage(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final u = ref.watch(authControllerProvider).user;
    return Scaffold(
      appBar: AppBar(title: const Text('编辑资料')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Center(
              child: Stack(children: [
                Avatar(path: u?.avatar, name: u?.nickname ?? '', radius: 44),
                Positioned(
                  right: 0,
                  bottom: 0,
                  child: InkWell(
                    onTap: _saving ? null : _pickAvatar,
                    child: CircleAvatar(
                      radius: 16,
                      backgroundColor: XZColors.primary,
                      child: _saving
                          ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                          : const Icon(Icons.camera_alt, size: 16, color: Colors.white),
                    ),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 18),
            TextFormField(controller: _nickname, decoration: const InputDecoration(labelText: '昵称（大家能看到）', prefixIcon: Icon(Icons.badge_outlined)), validator: (v) => (v == null || v.trim().isEmpty) ? '昵称不能为空' : null),
            const SizedBox(height: 12),
            TextFormField(controller: _bio, maxLength: 200, maxLines: 2, decoration: const InputDecoration(labelText: '一句话介绍自己（可选）', prefixIcon: Icon(Icons.notes))),
            const SizedBox(height: 12),
            TextFormField(controller: _realName, decoration: const InputDecoration(labelText: '真实姓名（仅管理员可见）', prefixIcon: Icon(Icons.person_outline)), validator: (v) => (v == null || v.trim().isEmpty) ? '请填写真实姓名' : null),
            const SizedBox(height: 12),
            TextFormField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: '手机号（仅管理员可见，可选）', prefixIcon: Icon(Icons.phone_outlined))),
            const SizedBox(height: 12),
            TextFormField(controller: _wechat, decoration: const InputDecoration(labelText: '微信号（仅管理员可见，可选）', prefixIcon: Icon(Icons.chat_outlined))),
            const SizedBox(height: 8),
            const Text('带「仅管理员可见」的字段不会展示给其他用户。', style: TextStyle(fontSize: 12, color: Colors.black45)),
            const SizedBox(height: 18),
            FilledButton(
              onPressed: _saving ? null : _save,
              child: _saving ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('保存'),
            ),
          ],
        ),
      ),
    );
  }
}
