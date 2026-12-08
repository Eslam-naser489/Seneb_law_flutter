import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:printing/printing.dart';
import 'package:seneb_law/app/settings/appearance_settings.dart';

class FinancePreview extends StatelessWidget {
  const FinancePreview({
    super.key,
    required this.bytes,
    required this.name,
    required this.authorize,
  });
  final Uint8List bytes;
  final String name;
  final Future<void> Function() authorize;
  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(
        context.bilingual(
          'معاينة المستند المالي',
          'Financial document preview',
        ),
      ),
    ),
    body: PdfPreview(
      build: (_) async {
        await authorize();
        return bytes;
      },
      allowSharing: false,
      allowPrinting: false,
      canChangeOrientation: false,
      canChangePageFormat: false,
      canDebug: false,
      actions: [
        IconButton(
          tooltip: context.bilingual('حفظ PDF', 'Save PDF'),
          icon: const Icon(Icons.save_alt),
          onPressed: () async {
            final dialogTitle = context.bilingual(
              'حفظ مستند مالي',
              'Save financial document',
            );
            final saveError = context.bilingual(
              'تعذر الحفظ. تحقق من الجلسة ومكان الملف.',
              'Could not save. Check the session and file location.',
            );
            try {
              await authorize();
              await FilePicker.saveFile(
                dialogTitle: dialogTitle,
                fileName: name,
                mimeType: 'application/pdf',
                bytes: bytes,
              );
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(SnackBar(content: Text(saveError)));
              }
            }
          },
        ),
        IconButton(
          tooltip: context.bilingual('طباعة', 'Print'),
          icon: const Icon(Icons.print),
          onPressed: () async {
            try {
              await authorize();
              await Printing.layoutPdf(
                name: name,
                onLayout: (_) async {
                  await authorize();
                  return bytes;
                },
              );
            } catch (_) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      context.bilingual('تعذرت الطباعة.', 'Printing failed.'),
                    ),
                  ),
                );
              }
            }
          },
        ),
      ],
    ),
  );
}
