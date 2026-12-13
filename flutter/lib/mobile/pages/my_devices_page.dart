import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart';
import 'package:flutter_hbb/mobile/pages/home_page.dart';
import 'package:flutter_hbb/mobile/widgets/uu_mobile.dart';

class MyDevicesPage extends StatelessWidget implements PageShape {
  const MyDevicesPage({super.key});

  @override
  String get title => translate('My devices');

  @override
  Widget get icon => const Icon(Icons.devices_rounded);

  @override
  List<Widget> get appBarActions => const [];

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
              child: RecentPeersView(menuPadding: null),
            ),
          ),
        ],
      ),
    );
  }
}
