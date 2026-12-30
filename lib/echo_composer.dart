import 'dart:io';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'supabase_service.dart';
import 'theme.dart';

/// Write a post (text and/or photo) inside an Echo
class EchoComposer extends StatefulWidget {
  final int echoId;
  const EchoComposer({super.key, required this.echoId});
  @override
  State<EchoComposer> createState() => _EchoComposerState();
}

class _EchoComposerState extends State<EchoComposer> {
  final _text = TextEditingController();
  File? _photo;
  bool _sending = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _pick() async {
    final x = await ImagePicker().pickImage(
        source: ImageSource.gallery, imageQuality: 80, maxWidth: 1600);
    if (x != null && mounted) setState(() => _photo = File(x.path));
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    if (_sending || (text.isEmpty && _photo == null)) return;
    setState(() => _sending = true);
    try {
      await EchoService.createEchoPost(
          echoId: widget.echoId,
          text: text.isEmpty ? null : text,
          image: _photo);
      _text.clear();
      _photo = null;
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Could not post: $e')));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        color: WerColors.charcoalRaised,
        padding: const EdgeInsets.all(8),
        child: Row(children: [
          IconButton(
            onPressed: _pick,
            icon: _photo == null
                ? const Icon(Icons.photo_outlined, color: WerColors.beige)
                : Image.file(_photo!, width: 32, height: 32, fit: BoxFit.cover),
          ),
          Expanded(
            child: TextField(
              controller: _text,
              minLines: 1,
              maxLines: 4,
              style: const TextStyle(color: WerColors.warmWhite),
              decoration: const InputDecoration(
                  hintText: 'Write a post',
                  hintStyle: TextStyle(color: WerColors.darkTextSub),
                  border: InputBorder.none),
            ),
          ),
          IconButton(
            onPressed: _sending ? null : _send,
            icon: Icon(_sending ? Icons.hourglass_top : Icons.send,
                color: WerColors.beige),
          ),
        ]),
      ),
    );
  }
}