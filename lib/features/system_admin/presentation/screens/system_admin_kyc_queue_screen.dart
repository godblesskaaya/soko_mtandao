import 'package:flutter/material.dart';
import 'package:soko_mtandao/features/system_admin/presentation/widgets/admin_case_queue.dart';

class SystemAdminKycQueueScreen extends StatelessWidget {
  const SystemAdminKycQueueScreen({super.key});

  @override
  Widget build(BuildContext context) =>
      const AdminCaseQueue(kind: AdminCaseKind.kyc);
}
