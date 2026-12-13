import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/address_book.dart';
import 'package:flutter_hbb/mobile/pages/home_page.dart';
import 'package:flutter_hbb/mobile/widgets/uu_mobile.dart';

class MyDevicesPage extends StatefulWidget implements PageShape {
  const MyDevicesPage({super.key});

  @override
  String get title => translate('My devices');

  @override
  Widget get icon => const Icon(Icons.devices_rounded);

  @override
  List<Widget> get appBarActions => const [];

  @override
  State<MyDevicesPage> createState() => _MyDevicesPageState();
}

class _MyDevicesPageState extends State<MyDevicesPage> {
  late final bool _previousHideTags;

  @override
  void initState() {
    super.initState();
    _previousHideTags = hideAbTagsPanel.value;
    hideAbTagsPanel.value = true;
  }

  @override
  void dispose() {
    hideAbTagsPanel.value = _previousHideTags;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      color: UuMobileColors.bg(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: AddressBook(
                  menuPadding: null, groupByOnline: true, hideSelf: true),
            ),
          ),
        ],
      ),
    );
  }
}
