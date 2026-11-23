// go_router configuration with ShellRoutes for layouts, named routes, and redirect

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soko_mtandao/core/constants/roles.dart';
import 'package:soko_mtandao/core/services/providers.dart';
import 'package:soko_mtandao/features/auth/presentation/screens/forgot_password_screen.dart';
import 'package:soko_mtandao/features/auth/presentation/screens/reset_password_screen.dart';
import 'package:soko_mtandao/features/booking/presentation/screens/booking_review_screen.dart';
import 'package:soko_mtandao/features/booking/presentation/screens/confirmation_screen.dart';
import 'package:soko_mtandao/features/booking/presentation/screens/payment_screen.dart';
import 'package:soko_mtandao/features/booking/presentation/screens/user_info_screen.dart';
import 'package:soko_mtandao/features/find_booking/presentation/screens/find_booking_screen.dart';
import 'package:soko_mtandao/features/find_hotels/presentation/screens/hotel_search_screen.dart';
import 'package:soko_mtandao/features/hotel_detail/presentation/screens/hotel_detail_screen.dart';
import 'package:soko_mtandao/features/legal/presentation/screens/contact_us_screen.dart';
import 'package:soko_mtandao/features/legal/presentation/screens/terms_and_conditions_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/add_hotel_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/add_offering_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/add_room_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/booking_list_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/manager_dashboard_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/manager_hotel_List_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/manager_hotel_detail_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/manager_booking_detail_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/manager_kyc_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/manager_notifications_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/manager_payments_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/manager_profile_edit_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/manager_room_details_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/manager_settings_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/manager_team_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/offering_management_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/room_management_screen.dart';
import 'package:soko_mtandao/features/management/presentation/screens/room_occupancy_calendar_screen.dart';
import 'package:soko_mtandao/features/onboarding/presentation/screens/manager_account_onboarding_screen.dart';
import 'package:soko_mtandao/features/onboarding/presentation/screens/property_due_diligence_screen.dart';
import 'package:soko_mtandao/features/onboarding/presentation/screens/onboarding_hub_screen.dart';
import 'package:soko_mtandao/features/onboarding/presentation/screens/pending_access_screen.dart';
import 'package:soko_mtandao/features/onboarding/presentation/screens/staff_onboarding_screen.dart';
import 'package:soko_mtandao/features/onboarding/presentation/screens/phone_verification_screen.dart';
import 'package:soko_mtandao/features/settings/presentation/screens/delete_account_screen.dart';
import 'package:soko_mtandao/features/settings/presentation/screens/profile_screen.dart';
import 'package:soko_mtandao/features/staff/presentation/screens/request_association_screen.dart';
import 'package:soko_mtandao/features/staff/presentation/screens/staff_home_screen.dart';
import 'package:soko_mtandao/features/splash/splash_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_account_controls_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_compliance_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_dashboard_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_dispute_review_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_disputes_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_kyc_queue_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_kyc_review_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_manager_application_review_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_manager_applications_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_manager_access_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_property_due_diligence_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_payout_accounts_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_refund_review_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_operations_report_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_notifications_screen.dart';
import 'package:soko_mtandao/features/system_admin/presentation/screens/system_admin_audit_history_screen.dart';
import 'package:soko_mtandao/layouts/admin_layout.dart';
import 'package:soko_mtandao/layouts/app_layout.dart';
import 'package:soko_mtandao/layouts/auth_layout.dart';
import 'package:soko_mtandao/core/utils/stay_dates.dart';
import 'package:soko_mtandao/router/redirect_logic.dart';
import 'package:soko_mtandao/router/route_names.dart';
import '../../features/guest_home/presentation/screens/explore_screen.dart';
import '../../features/auth/presentation/screens/login_screen.dart';
import '../../features/auth/presentation/screens/signup_screen.dart';
// import '../../features/staff_home/presentation/screens/staff_dashboard.dart';
// import '../../features/hotel_admin/presentation/screens/hotel_admin_dashboard.dart';
// import '../../features/system_admin/presentation/screens/system_admin_dashboard.dart';

class AppRouter {
  static GoRouter createRouter(WidgetRef ref) {
    final authNotifier = ref.read(authNotifierProvider);
    final analytics = ref.read(analyticsServiceProvider);
    void trackManagerScreen(String route) {
      analytics.track('manager_target_screen_loaded', params: {'route': route});
    }

    final router = GoRouter(
      initialLocation: RouteNames.splash,
      refreshListenable: authNotifier,
      routes: [
        // Splash
        GoRoute(
            path: RouteNames.splash,
            name: 'splash',
            builder: (c, s) => const SplashScreen()),
        GoRoute(
            path: RouteNames.deleteAccount,
            name: 'deleteAccount',
            builder: (c, s) {
              final isManagerStr = s.pathParameters['isManager'] ?? 'false';
              final isManager = isManagerStr.toLowerCase() == 'true';
              return DeleteAccountScreen(isManager: isManager);
            }),
        GoRoute(
          path: RouteNames.onboardingHub,
          name: 'onboardingHub',
          builder: (c, s) => const OnboardingHubScreen(),
        ),
        GoRoute(
          path: RouteNames.managerOnboarding,
          name: 'managerOnboarding',
          builder: (c, s) => const ManagerAccountOnboardingScreen(),
        ),
        GoRoute(
          path: RouteNames.staffOnboarding,
          name: 'staffOnboarding',
          builder: (c, s) => const StaffOnboardingScreen(),
        ),
        GoRoute(
          path: RouteNames.phoneVerification,
          name: 'phoneVerification',
          builder: (c, s) => const PhoneVerificationScreen(),
        ),
        GoRoute(
          path: RouteNames.pendingAccess,
          name: 'pendingAccess',
          builder: (c, s) => const PendingAccessScreen(),
        ),
        GoRoute(
          path: RouteNames.termsAndConditions,
          name: 'termsAndConditions',
          builder: (c, s) => const TermsAndConditionsScreen(),
        ),
        GoRoute(
          path: RouteNames.contactUs,
          name: 'contactUs',
          builder: (c, s) => const ContactUsScreen(),
        ),

        // Auth layout
        ShellRoute(
          builder: (context, state, child) => AuthLayout(child: child),
          routes: [
            GoRoute(
                path: RouteNames.login,
                name: 'login',
                builder: (c, s) => const LoginScreen()),
            GoRoute(
                path: RouteNames.signup,
                name: 'signup',
                builder: (c, s) => const SignupScreen()),
            GoRoute(
                path: RouteNames.resetPassword,
                name: 'resetPassword',
                builder: (c, s) => const ResetPasswordScreen()),
            GoRoute(
                path: RouteNames.forgotPassword,
                name: 'forgotPassword',
                builder: (c, s) => const ForgotPasswordScreen()),
          ],
        ),

        // App layout (guest/customer/staff) - nested ShellRoute with dynamic bottom nav
        ShellRoute(
          builder: (context, state, child) {
            final selectedIndex =
                _computeIndex(state.uri.path, authNotifier.role);
            return AppLayout(selectedIndex: selectedIndex, child: child);
          },
          routes: [
            GoRoute(
                path: RouteNames.guestHome,
                name: 'guestHome',
                builder: (c, s) => const ExploreMapScreen()),
            GoRoute(
                path: RouteNames.hotels,
                name: 'hotels',
                builder: (c, s) => const HotelSearchScreen()),
            GoRoute(
                path: RouteNames.bookings,
                name: 'bookings',
                builder: (c, s) => const FindBookingScreen()),
            GoRoute(
              path: RouteNames.profile,
              name: 'profile',
              builder: (c, s) => const ProfileScreen(),
            ),
            GoRoute(
                path: RouteNames.staffHome,
                name: 'staffHome',
                builder: (c, s) => const StaffHomeScreen()),
            GoRoute(
                path: RouteNames.hotelDetail,
                name: 'hotelDetail',
                builder: (c, s) {
                  final hotelId = s.pathParameters['hotelId'] ?? '';
                  final firstNight = DateTime.tryParse(
                      s.uri.queryParameters['firstNight'] ??
                          s.uri.queryParameters['checkIn'] ??
                          '');
                  final explicitLastNight = DateTime.tryParse(
                      s.uri.queryParameters['lastNight'] ?? '');
                  final legacyCheckOut = DateTime.tryParse(
                      s.uri.queryParameters['checkOut'] ?? '');
                  final lastNight = explicitLastNight ??
                      (legacyCheckOut == null
                          ? null
                          : toLastNight(legacyCheckOut));
                  return HotelDetailScreen(
                    hotelId: hotelId,
                    initialFirstNight: firstNight,
                    initialLastNight: lastNight,
                  );
                }),
            GoRoute(
              path: RouteNames.bookingInitiate,
              name: 'bookingInitiate',
              builder: (c, s) => const UserInfoScreen(),
            ),
            GoRoute(
              path: '${RouteNames.bookingReview}/:id',
              name: 'bookingReview',
              builder: (c, s) =>
                  BookingReviewScreen(bookingId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '${RouteNames.payment}/:id',
              name: 'payment',
              builder: (c, s) =>
                  PaymentScreen(bookingId: s.pathParameters['id']!),
            ),
            GoRoute(
              path: '${RouteNames.bookingConfirmation}/:id',
              name: 'bookingConfirmation',
              builder: (c, s) =>
                  BookingConfirmationScreen(bookingId: s.pathParameters['id']!),
            ),
            GoRoute(
                path: RouteNames.requestHotelAssociation,
                name: 'requestAssociation',
                builder: (c, s) => const RequestAssociationScreen()),
          ],
        ),

        // Admin layout
        ShellRoute(
          builder: (context, state, child) {
            final selectedAdminIndex =
                _computeIndex(state.uri.path, authNotifier.role);
            return AdminLayout(
              selectedIndex: selectedAdminIndex,
              child: child,
            );
          },
          routes: [
            GoRoute(
                path: RouteNames.hotelAdminHome,
                name: 'hotelAdmin',
                builder: (c, s) {
                  trackManagerScreen('hotelAdmin');
                  return ManagerDashboardScreen();
                }),
            GoRoute(
                path: RouteNames.systemAdminHome,
                name: 'systemAdmin',
                builder: (c, s) => const SystemAdminDashboardScreen()),
            GoRoute(
              path: RouteNames.systemAdminKycQueue,
              name: 'systemAdminKycQueue',
              builder: (c, s) => const SystemAdminKycQueueScreen(),
            ),
            GoRoute(
              path: '${RouteNames.systemAdminKycQueue}/:userId',
              name: 'systemAdminKycReview',
              builder: (c, s) => SystemAdminKycReviewScreen(
                userId: s.pathParameters['userId']!,
              ),
            ),
            GoRoute(
              path: RouteNames.systemAdminManagerApplications,
              name: 'systemAdminManagerApplications',
              builder: (c, s) =>
                  const SystemAdminManagerApplicationsScreen(),
            ),
            GoRoute(
              path: RouteNames.systemAdminManagerAccess,
              name: 'systemAdminManagerAccess',
              builder: (c, s) => const SystemAdminManagerAccessScreen(),
            ),
            GoRoute(
              path: RouteNames.systemAdminProperties,
              name: 'systemAdminProperties',
              builder: (c, s) => const SystemAdminPropertyQueueScreen(),
            ),
            GoRoute(
              path: '${RouteNames.systemAdminProperties}/:hotelId',
              name: 'systemAdminPropertyReview',
              builder: (c, s) => SystemAdminPropertyReviewScreen(hotelId: s.pathParameters['hotelId']!),
            ),
            GoRoute(
              path: RouteNames.propertyVerification,
              name: 'propertyVerification',
              builder: (c, s) => PropertyDueDiligenceScreen(hotelId: s.pathParameters['hotelId']!),
            ),
            GoRoute(
              path:
                  '${RouteNames.systemAdminManagerApplications}/:applicationId',
              name: 'systemAdminManagerApplicationReview',
              builder: (c, s) => SystemAdminManagerApplicationReviewScreen(
                applicationId: s.pathParameters['applicationId']!,
              ),
            ),
            GoRoute(
              path: RouteNames.systemAdminDisputes,
              name: 'systemAdminDisputes',
              builder: (c, s) => const SystemAdminDisputesScreen(),
            ),
            GoRoute(
              path: '${RouteNames.systemAdminDisputes}/:disputeId',
              name: 'systemAdminDisputeReview',
              builder: (c, s) => SystemAdminDisputeReviewScreen(
                disputeId: s.pathParameters['disputeId']!,
              ),
            ),
            GoRoute(
              path: RouteNames.systemAdminAccounts,
              name: 'systemAdminAccounts',
              builder: (c, s) => const SystemAdminAccountControlsScreen(),
            ),
            GoRoute(
              path: RouteNames.systemAdminCompliance,
              name: 'systemAdminCompliance',
              builder: (c, s) => const SystemAdminComplianceScreen(),
            ),
            GoRoute(
              path: '/system-admin/payout-accounts',
              name: 'systemAdminPayoutAccounts',
              builder: (c, s) => const SystemAdminPayoutAccountsScreen(),
            ),
            GoRoute(
              path: '/system-admin/payout-accounts/:accountId',
              name: 'systemAdminPayoutAccountReview',
              builder: (c, s) => SystemAdminPayoutAccountReviewScreen(
                accountId: s.pathParameters['accountId']!,
              ),
            ),
            GoRoute(
              path: '/system-admin/refunds/:refundId',
              name: 'systemAdminRefundReview',
              builder: (c, s) => SystemAdminRefundReviewScreen(
                refundId: s.pathParameters['refundId']!,
              ),
            ),
            GoRoute(
              path: '/system-admin/reports',
              name: 'systemAdminReports',
              builder: (c, s) => const SystemAdminOperationsReportScreen(),
            ),
            GoRoute(
              path: '/system-admin/notifications',
              name: 'systemAdminNotifications',
              builder: (c, s) => const SystemAdminNotificationsScreen(),
            ),
            GoRoute(
              path: '/system-admin/audit',
              name: 'systemAdminAuditHistory',
              builder: (c, s) => const SystemAdminAuditHistoryScreen(),
            ),
            GoRoute(
              path: RouteNames.managerHotel,
              name: 'hotelPage',
              builder: (c, s) {
                trackManagerScreen('hotelPage');
                return ManagerHotelDetailScreen(
                    hotelId: s.pathParameters['hotelId']!);
              },
            ),
            GoRoute(
              path: '${RouteNames.hotelList}/:managerUserId',
              name: 'hotelList',
              builder: (c, s) {
                trackManagerScreen('hotelList');
                return ManagerHotelListScreen(
                    managerUserId: s.pathParameters['managerUserId']!);
              },
            ),
            GoRoute(
              path: RouteNames.addHotel,
              name: 'addHotel',
              builder: (c, s) {
                trackManagerScreen('addHotel');
                return AddHotelScreen();
              },
            ),
            GoRoute(
              path: RouteNames.offerings,
              name: 'offerings',
              builder: (c, s) {
                trackManagerScreen('offerings');
                return OfferingListScreen(
                    hotelId: s.pathParameters['hotelId']!);
              },
            ),
            GoRoute(
              path: RouteNames.addOfferings,
              name: 'addOfferings',
              builder: (c, s) =>
                  OfferingScreen(hotelId: s.pathParameters['hotelId']!),
            ),
            GoRoute(
              path: RouteNames.rooms,
              name: 'rooms',
              builder: (c, s) {
                trackManagerScreen('rooms');
                return RoomListScreen(hotelId: s.pathParameters['hotelId']!);
              },
            ),
            GoRoute(
              path: RouteNames.addRooms,
              name: 'addRooms',
              builder: (c, s) =>
                  RoomScreen(hotelId: s.pathParameters['hotelId']!),
            ),
            GoRoute(
              path: RouteNames.editOffering,
              name: 'editOffering',
              builder: (c, s) => OfferingScreen(
                hotelId: s.pathParameters['hotelId']!,
                offeringId: s.pathParameters['offeringId']!,
              ),
            ),
            GoRoute(
              path: RouteNames.editRoom,
              name: 'editRoom',
              builder: (c, s) => RoomScreen(
                hotelId: s.pathParameters['hotelId']!,
                roomId: s.pathParameters['roomId']!,
              ),
            ),
            GoRoute(
              path: RouteNames.roomDetails,
              name: 'roomDetails',
              builder: (c, s) =>
                  ManagerRoomDetailsPage(roomId: s.pathParameters['roomId']!),
            ),
            GoRoute(
              path: RouteNames.roomBookings,
              name: 'roomBookings',
              builder: (c, s) => RoomOccupancyCalendarScreen(
                  roomId: s.pathParameters['roomId']!),
            ),
            GoRoute(
              path: RouteNames.hotelBookings,
              name: 'hotelBookings',
              builder: (c, s) {
                trackManagerScreen('hotelBookings');
                return BookingListScreen(hotelId: s.pathParameters['hotelId']!);
              },
            ),
            GoRoute(
              path: RouteNames.managerPayments,
              name: 'managerPayments',
              builder: (c, s) {
                trackManagerScreen('managerPayments');
                return ManagerPaymentsScreen(
                    hotelId: s.pathParameters['hotelId']!);
              },
            ),
            GoRoute(
              path: RouteNames.editHotel,
              name: 'editHotel',
              builder: (c, s) =>
                  AddHotelScreen(hotelId: s.pathParameters['hotelId']!),
            ),
            GoRoute(
              path: RouteNames.settings,
              name: 'settings',
              builder: (c, s) {
                trackManagerScreen('settings');
                return const ManagerSettingsScreen();
              },
            ),
            GoRoute(
              path: RouteNames.managerTeam,
              name: 'managerTeam',
              builder: (c, s) => const ManagerTeamScreen(),
            ),
            GoRoute(
              path: RouteNames.managerNotifications,
              name: 'notifications',
              builder: (c, s) {
                trackManagerScreen('notifications');
                return const ManagerNotificationsScreen();
              },
            ),
            GoRoute(
              path: RouteNames.managerKyc,
              name: 'managerKyc',
              builder: (c, s) {
                trackManagerScreen('managerKyc');
                return const ManagerKycScreen();
              },
            ),
            GoRoute(
              path: RouteNames.editManagerProfile,
              name: 'editManagerProfile',
              builder: (c, s) {
                trackManagerScreen('editManagerProfile');
                return const ManagerProfileEditScreen();
              },
            ),
            GoRoute(
              path: RouteNames.managerBookingDetail,
              name: 'managerBookingDetail',
              builder: (c, s) {
                trackManagerScreen('managerBookingDetail');
                return ManagerBookingDetailScreen(
                  bookingId: s.pathParameters['bookingId']!,
                );
              },
            ),
          ],
        ),
      ],
      redirect: (context, state) {
        // Get concrete auth & role state
        final isLoggedIn = authNotifier.isLoggedIn;
        final role = authNotifier.role;
        final accessProfile = authNotifier.accessProfile;
        final isInPasswordRecovery = authNotifier.isInPasswordRecovery;

        final redirect = globalRedirect(state.uri,
            isLoggedIn: isLoggedIn,
            role: role,
            accessProfile: accessProfile,
            isInPasswordRecovery: isInPasswordRecovery,
            isAuthInitialized: authNotifier.isInitialized,
            isRoleResolved: authNotifier.isRoleResolved);
        return redirect;
      },
      errorBuilder: (context, state) {
        analytics
            .track('route_not_found', params: {'path': state.uri.toString()});
        return const Scaffold(body: Center(child: Text('Page not found')));
      },
    );

    return router;
  }
}

_computeIndex(String location, UserRole role) {
  bool matchesPath(String template) {
    final staticPrefix = template.split('/:').first;
    final hasPathParameter = template.contains('/:');
    return hasPathParameter
        ? location.startsWith('$staticPrefix/')
        : location == staticPrefix;
  }

  // compute bottom nav index based on route and role
  if (role == UserRole.customer || role == UserRole.guest) {
    if (location.startsWith(RouteNames.guestHome)) return 0;
    if (location.startsWith(RouteNames.hotels)) return 1;
    if (location.startsWith(RouteNames.bookings)) return 2;
    if (location.startsWith(RouteNames.profile)) return 3;
  }
  if (role == UserRole.staff) {
    if (location.startsWith(RouteNames.staffHome)) return 0;
    if (location.startsWith(RouteNames.bookings)) return 1;
    if (location.startsWith(RouteNames.profile)) return 2;
  }
  if (role == UserRole.systemAdmin) {
    if (location.startsWith(RouteNames.systemAdminHome)) return 0;
    if (location.startsWith(RouteNames.profile)) return 1;
  }

  if (role == UserRole.hotelAdmin) {
    if (location.startsWith(RouteNames.hotelAdminHome)) return 0;
    if (matchesPath(RouteNames.managerHotel) ||
        matchesPath(RouteNames.editHotel)) return 1;
    if (matchesPath(RouteNames.offerings) ||
        matchesPath(RouteNames.editOffering) ||
        matchesPath(RouteNames.addOfferings)) return 2;
    if (matchesPath(RouteNames.rooms) ||
        matchesPath(RouteNames.editRoom) ||
        matchesPath(RouteNames.addRooms)) return 3;
    if (matchesPath(RouteNames.hotelBookings) ||
        matchesPath(RouteNames.managerPayments) ||
        matchesPath(RouteNames.managerBookingDetail)) return 4;
    if (location.startsWith(RouteNames.profile)) return 5;
  }
  return 0;
}
