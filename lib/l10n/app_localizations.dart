import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'app_localizations_en.dart';
import 'app_localizations_hi.dart';
import 'app_localizations_ta.dart';
import 'app_localizations_te.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of AppLocalizations
/// returned by `AppLocalizations.of(context)`.
///
/// Applications need to include `AppLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'l10n/app_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: AppLocalizations.localizationsDelegates,
///   supportedLocales: AppLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the AppLocalizations.supportedLocales
/// property.
abstract class AppLocalizations {
  AppLocalizations(String locale)
      : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static AppLocalizations? of(BuildContext context) {
    return Localizations.of<AppLocalizations>(context, AppLocalizations);
  }

  static const LocalizationsDelegate<AppLocalizations> delegate =
      _AppLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
    delegate,
    GlobalMaterialLocalizations.delegate,
    GlobalCupertinoLocalizations.delegate,
    GlobalWidgetsLocalizations.delegate,
  ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('en'),
    Locale('hi'),
    Locale('ta'),
    Locale('te')
  ];

  /// No description provided for @appTitle.
  ///
  /// In en, this message translates to:
  /// **'EverGreen'**
  String get appTitle;

  /// No description provided for @dashboard.
  ///
  /// In en, this message translates to:
  /// **'Dashboard'**
  String get dashboard;

  /// No description provided for @settings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get settings;

  /// No description provided for @language.
  ///
  /// In en, this message translates to:
  /// **'Language'**
  String get language;

  /// No description provided for @pushNotifications.
  ///
  /// In en, this message translates to:
  /// **'Push Notifications'**
  String get pushNotifications;

  /// No description provided for @darkMode.
  ///
  /// In en, this message translates to:
  /// **'Dark Mode'**
  String get darkMode;

  /// No description provided for @logout.
  ///
  /// In en, this message translates to:
  /// **'Logout'**
  String get logout;

  /// No description provided for @search.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get search;

  /// No description provided for @users.
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get users;

  /// No description provided for @tasks.
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get tasks;

  /// No description provided for @amcs.
  ///
  /// In en, this message translates to:
  /// **'AMCs'**
  String get amcs;

  /// No description provided for @reports.
  ///
  /// In en, this message translates to:
  /// **'Reports & Export'**
  String get reports;

  /// No description provided for @profile.
  ///
  /// In en, this message translates to:
  /// **'Profile'**
  String get profile;

  /// No description provided for @accountSettings.
  ///
  /// In en, this message translates to:
  /// **'Account Settings'**
  String get accountSettings;

  /// No description provided for @preferences.
  ///
  /// In en, this message translates to:
  /// **'Preferences'**
  String get preferences;

  /// No description provided for @account.
  ///
  /// In en, this message translates to:
  /// **'Account'**
  String get account;

  /// No description provided for @changePassword.
  ///
  /// In en, this message translates to:
  /// **'Change Password'**
  String get changePassword;

  /// No description provided for @manageRoles.
  ///
  /// In en, this message translates to:
  /// **'Manage Roles & Permissions'**
  String get manageRoles;

  /// No description provided for @languageSelected.
  ///
  /// In en, this message translates to:
  /// **'Language set to {language}'**
  String languageSelected(Object language);

  /// No description provided for @notificationsEnabled.
  ///
  /// In en, this message translates to:
  /// **'Notifications enabled'**
  String get notificationsEnabled;

  /// No description provided for @notificationsDisabled.
  ///
  /// In en, this message translates to:
  /// **'Notifications turned off'**
  String get notificationsDisabled;

  /// No description provided for @darkModeOn.
  ///
  /// In en, this message translates to:
  /// **'Dark mode on'**
  String get darkModeOn;

  /// No description provided for @darkModeOff.
  ///
  /// In en, this message translates to:
  /// **'Dark mode off'**
  String get darkModeOff;

  /// No description provided for @businessSummary.
  ///
  /// In en, this message translates to:
  /// **'Business Summary'**
  String get businessSummary;

  /// No description provided for @currentTotals.
  ///
  /// In en, this message translates to:
  /// **'Current totals'**
  String get currentTotals;

  /// No description provided for @totalUsers.
  ///
  /// In en, this message translates to:
  /// **'Users'**
  String get totalUsers;

  /// No description provided for @totalTasks.
  ///
  /// In en, this message translates to:
  /// **'Tasks'**
  String get totalTasks;

  /// No description provided for @totalAmcs.
  ///
  /// In en, this message translates to:
  /// **'AMCs'**
  String get totalAmcs;

  /// No description provided for @overview.
  ///
  /// In en, this message translates to:
  /// **'Overview'**
  String get overview;

  /// No description provided for @thisMonth.
  ///
  /// In en, this message translates to:
  /// **'This month'**
  String get thisMonth;

  /// No description provided for @openTasks.
  ///
  /// In en, this message translates to:
  /// **'Open Tasks'**
  String get openTasks;

  /// No description provided for @closedTasks.
  ///
  /// In en, this message translates to:
  /// **'Confirmed Tasks'**
  String get closedTasks;

  /// No description provided for @open.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get open;

  /// No description provided for @hold.
  ///
  /// In en, this message translates to:
  /// **'Hold'**
  String get hold;

  /// No description provided for @inProgress.
  ///
  /// In en, this message translates to:
  /// **'In Progress'**
  String get inProgress;

  /// No description provided for @closed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get closed;

  /// No description provided for @confirmed.
  ///
  /// In en, this message translates to:
  /// **'Confirmed'**
  String get confirmed;

  /// No description provided for @poc.
  ///
  /// In en, this message translates to:
  /// **'POC'**
  String get poc;

  /// No description provided for @companyManagers.
  ///
  /// In en, this message translates to:
  /// **'Company Managers'**
  String get companyManagers;

  /// No description provided for @egManagers.
  ///
  /// In en, this message translates to:
  /// **'EG Managers'**
  String get egManagers;

  /// No description provided for @serviceEngineers.
  ///
  /// In en, this message translates to:
  /// **'Service Engineers'**
  String get serviceEngineers;

  /// No description provided for @allUsers.
  ///
  /// In en, this message translates to:
  /// **'All Users'**
  String get allUsers;

  /// No description provided for @home.
  ///
  /// In en, this message translates to:
  /// **'Home'**
  String get home;

  /// No description provided for @all.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get all;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @save.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get save;

  /// No description provided for @create.
  ///
  /// In en, this message translates to:
  /// **'Create'**
  String get create;

  /// No description provided for @add.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get add;

  /// No description provided for @bulkUpload.
  ///
  /// In en, this message translates to:
  /// **'Bulk Upload'**
  String get bulkUpload;

  /// No description provided for @submit.
  ///
  /// In en, this message translates to:
  /// **'Submit'**
  String get submit;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @taskTotalsCouldNotBeLoaded.
  ///
  /// In en, this message translates to:
  /// **'Task totals could not be loaded.'**
  String get taskTotalsCouldNotBeLoaded;

  /// No description provided for @orgAnalyticsCouldNotBeLoaded.
  ///
  /// In en, this message translates to:
  /// **'Organization analytics could not be loaded.'**
  String get orgAnalyticsCouldNotBeLoaded;

  /// No description provided for @loading.
  ///
  /// In en, this message translates to:
  /// **'Loading...'**
  String get loading;

  /// No description provided for @taskBoard.
  ///
  /// In en, this message translates to:
  /// **'Task Board'**
  String get taskBoard;

  /// No description provided for @usersList.
  ///
  /// In en, this message translates to:
  /// **'Users List'**
  String get usersList;

  /// No description provided for @amcRenewals.
  ///
  /// In en, this message translates to:
  /// **'AMC Renewals'**
  String get amcRenewals;

  /// No description provided for @pmSchedule.
  ///
  /// In en, this message translates to:
  /// **'PM Schedule'**
  String get pmSchedule;

  /// No description provided for @analytics.
  ///
  /// In en, this message translates to:
  /// **'Analytics'**
  String get analytics;

  /// No description provided for @notifications.
  ///
  /// In en, this message translates to:
  /// **'Notifications'**
  String get notifications;

  /// No description provided for @announcements.
  ///
  /// In en, this message translates to:
  /// **'Announcements'**
  String get announcements;

  /// No description provided for @scanner.
  ///
  /// In en, this message translates to:
  /// **'Scanner'**
  String get scanner;

  /// No description provided for @companyList.
  ///
  /// In en, this message translates to:
  /// **'Company\'s List'**
  String get companyList;

  /// No description provided for @myTasks.
  ///
  /// In en, this message translates to:
  /// **'My Tasks'**
  String get myTasks;

  /// No description provided for @myServiceTasks.
  ///
  /// In en, this message translates to:
  /// **'My Service Tasks'**
  String get myServiceTasks;

  /// No description provided for @createTask.
  ///
  /// In en, this message translates to:
  /// **'Create Task'**
  String get createTask;

  /// No description provided for @addUser.
  ///
  /// In en, this message translates to:
  /// **'Add User'**
  String get addUser;

  /// No description provided for @technicians.
  ///
  /// In en, this message translates to:
  /// **'Service Engineers'**
  String get technicians;

  /// No description provided for @ticketQueue.
  ///
  /// In en, this message translates to:
  /// **'Ticket Queue'**
  String get ticketQueue;

  /// No description provided for @createCompany.
  ///
  /// In en, this message translates to:
  /// **'Create Company'**
  String get createCompany;

  /// No description provided for @activityHistory.
  ///
  /// In en, this message translates to:
  /// **'Activity History'**
  String get activityHistory;

  /// No description provided for @enquiries.
  ///
  /// In en, this message translates to:
  /// **'Enquiries'**
  String get enquiries;

  /// No description provided for @globalSearch.
  ///
  /// In en, this message translates to:
  /// **'Global Search'**
  String get globalSearch;

  /// No description provided for @addEquipment.
  ///
  /// In en, this message translates to:
  /// **'Add Equipment'**
  String get addEquipment;

  /// No description provided for @createAmc.
  ///
  /// In en, this message translates to:
  /// **'Create Company'**
  String get createAmc;

  /// No description provided for @upload.
  ///
  /// In en, this message translates to:
  /// **'Upload'**
  String get upload;

  /// No description provided for @downloadQr.
  ///
  /// In en, this message translates to:
  /// **'Download QR'**
  String get downloadQr;

  /// No description provided for @technicianPerformance.
  ///
  /// In en, this message translates to:
  /// **'Service Engineer Performance'**
  String get technicianPerformance;

  /// No description provided for @auditLog.
  ///
  /// In en, this message translates to:
  /// **'Activity History'**
  String get auditLog;

  /// No description provided for @pmScheduleShort.
  ///
  /// In en, this message translates to:
  /// **'PM Schedule'**
  String get pmScheduleShort;

  /// No description provided for @noData.
  ///
  /// In en, this message translates to:
  /// **'No data'**
  String get noData;

  /// No description provided for @welcome.
  ///
  /// In en, this message translates to:
  /// **'Welcome'**
  String get welcome;

  /// No description provided for @welcomeBack.
  ///
  /// In en, this message translates to:
  /// **'Welcome back,'**
  String get welcomeBack;

  /// No description provided for @support.
  ///
  /// In en, this message translates to:
  /// **'Support'**
  String get support;

  /// No description provided for @exportServiceReport.
  ///
  /// In en, this message translates to:
  /// **'Export Service Report (CSV)'**
  String get exportServiceReport;

  /// No description provided for @offlineData.
  ///
  /// In en, this message translates to:
  /// **'Offline Data'**
  String get offlineData;

  /// No description provided for @cached.
  ///
  /// In en, this message translates to:
  /// **'Cached'**
  String get cached;

  /// No description provided for @helpCenter.
  ///
  /// In en, this message translates to:
  /// **'Help Center'**
  String get helpCenter;

  /// No description provided for @sendFeedback.
  ///
  /// In en, this message translates to:
  /// **'Send Feedback'**
  String get sendFeedback;

  /// No description provided for @termsOfService.
  ///
  /// In en, this message translates to:
  /// **'Terms of Service'**
  String get termsOfService;

  /// No description provided for @privacyPolicy.
  ///
  /// In en, this message translates to:
  /// **'Privacy Policy'**
  String get privacyPolicy;

  /// No description provided for @equipmentList.
  ///
  /// In en, this message translates to:
  /// **'Equipment List'**
  String get equipmentList;

  /// No description provided for @createIndividualTask.
  ///
  /// In en, this message translates to:
  /// **'Create Individual Task'**
  String get createIndividualTask;

  /// No description provided for @issueTypes.
  ///
  /// In en, this message translates to:
  /// **'Issue Types'**
  String get issueTypes;

  /// No description provided for @uploadEquipments.
  ///
  /// In en, this message translates to:
  /// **'Upload Equipments Excel Data'**
  String get uploadEquipments;

  /// No description provided for @uploadTechnicians.
  ///
  /// In en, this message translates to:
  /// **'Upload Service Engineers Excel Data'**
  String get uploadTechnicians;

  /// No description provided for @uploadCompanies.
  ///
  /// In en, this message translates to:
  /// **'Upload Company Excel Data'**
  String get uploadCompanies;

  /// No description provided for @menu.
  ///
  /// In en, this message translates to:
  /// **'MENU'**
  String get menu;

  /// No description provided for @searchUsers.
  ///
  /// In en, this message translates to:
  /// **'Search Users'**
  String get searchUsers;

  /// No description provided for @createdBy.
  ///
  /// In en, this message translates to:
  /// **'Created By'**
  String get createdBy;

  /// No description provided for @createdOn.
  ///
  /// In en, this message translates to:
  /// **'Created On'**
  String get createdOn;

  /// No description provided for @active.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get active;

  /// No description provided for @inactive.
  ///
  /// In en, this message translates to:
  /// **'Inactive'**
  String get inactive;

  /// No description provided for @email.
  ///
  /// In en, this message translates to:
  /// **'Email'**
  String get email;

  /// No description provided for @mobile.
  ///
  /// In en, this message translates to:
  /// **'Mobile'**
  String get mobile;

  /// No description provided for @company.
  ///
  /// In en, this message translates to:
  /// **'Company'**
  String get company;

  /// No description provided for @notAssigned.
  ///
  /// In en, this message translates to:
  /// **'Not Assigned'**
  String get notAssigned;

  /// No description provided for @notAvailable.
  ///
  /// In en, this message translates to:
  /// **'Not Available'**
  String get notAvailable;

  /// No description provided for @allUsersCount.
  ///
  /// In en, this message translates to:
  /// **'All Users'**
  String get allUsersCount;

  /// No description provided for @superAdmins.
  ///
  /// In en, this message translates to:
  /// **'Super Admins'**
  String get superAdmins;

  /// No description provided for @egManagersSection.
  ///
  /// In en, this message translates to:
  /// **'EG Managers'**
  String get egManagersSection;

  /// No description provided for @companyManagersSection.
  ///
  /// In en, this message translates to:
  /// **'Company Managers'**
  String get companyManagersSection;

  /// No description provided for @pocsSection.
  ///
  /// In en, this message translates to:
  /// **'POCs'**
  String get pocsSection;

  /// No description provided for @serviceEngineersSection.
  ///
  /// In en, this message translates to:
  /// **'Service Engineers'**
  String get serviceEngineersSection;

  /// No description provided for @othersSection.
  ///
  /// In en, this message translates to:
  /// **'Others'**
  String get othersSection;

  /// No description provided for @equipmentListTitle.
  ///
  /// In en, this message translates to:
  /// **'Equipment List'**
  String get equipmentListTitle;

  /// No description provided for @goodMorning.
  ///
  /// In en, this message translates to:
  /// **'Good morning'**
  String get goodMorning;

  /// No description provided for @goodAfternoon.
  ///
  /// In en, this message translates to:
  /// **'Good afternoon'**
  String get goodAfternoon;

  /// No description provided for @goodEvening.
  ///
  /// In en, this message translates to:
  /// **'Good evening'**
  String get goodEvening;

  /// No description provided for @dashboardSubtitle.
  ///
  /// In en, this message translates to:
  /// **'Here\'s what\'s happening with your tasks today.'**
  String get dashboardSubtitle;

  /// No description provided for @acrossAccessLevels.
  ///
  /// In en, this message translates to:
  /// **'Across access levels'**
  String get acrossAccessLevels;

  /// No description provided for @serviceContracts.
  ///
  /// In en, this message translates to:
  /// **'Service contracts'**
  String get serviceContracts;

  /// No description provided for @allStatuses.
  ///
  /// In en, this message translates to:
  /// **'All statuses'**
  String get allStatuses;

  /// No description provided for @pocLabel.
  ///
  /// In en, this message translates to:
  /// **'POC'**
  String get pocLabel;

  /// No description provided for @usersByAccessLevel.
  ///
  /// In en, this message translates to:
  /// **'Users by Access Level'**
  String get usersByAccessLevel;

  /// No description provided for @taskThroughput.
  ///
  /// In en, this message translates to:
  /// **'Task Throughput'**
  String get taskThroughput;

  /// No description provided for @equipmentAndContracts.
  ///
  /// In en, this message translates to:
  /// **'Equipment & Contracts'**
  String get equipmentAndContracts;

  /// No description provided for @openLabel.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get openLabel;

  /// No description provided for @closedLabel.
  ///
  /// In en, this message translates to:
  /// **'Confirmed'**
  String get closedLabel;

  /// No description provided for @equipmentLabel.
  ///
  /// In en, this message translates to:
  /// **'Equipment'**
  String get equipmentLabel;

  /// No description provided for @amcsLabel.
  ///
  /// In en, this message translates to:
  /// **'AMCs'**
  String get amcsLabel;

  /// No description provided for @reportsTitle.
  ///
  /// In en, this message translates to:
  /// **'Reports'**
  String get reportsTitle;

  /// No description provided for @openTasksCard.
  ///
  /// In en, this message translates to:
  /// **'Open Tasks'**
  String get openTasksCard;

  /// No description provided for @closedMoCard.
  ///
  /// In en, this message translates to:
  /// **'Closed (mo)'**
  String get closedMoCard;

  /// No description provided for @taskStatus.
  ///
  /// In en, this message translates to:
  /// **'Task Status'**
  String get taskStatus;

  /// No description provided for @taskStatusOverview.
  ///
  /// In en, this message translates to:
  /// **'Task Status Overview'**
  String get taskStatusOverview;

  /// No description provided for @taskStatusDistribution.
  ///
  /// In en, this message translates to:
  /// **'Distribution of tasks by status'**
  String get taskStatusDistribution;

  /// No description provided for @noTasksYet.
  ///
  /// In en, this message translates to:
  /// **'No tasks yet'**
  String get noTasksYet;

  /// No description provided for @totalLabel.
  ///
  /// In en, this message translates to:
  /// **'total'**
  String get totalLabel;

  /// No description provided for @taskStatusOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get taskStatusOpen;

  /// No description provided for @taskStatusInProgress.
  ///
  /// In en, this message translates to:
  /// **'In Progress'**
  String get taskStatusInProgress;

  /// No description provided for @taskStatusHold.
  ///
  /// In en, this message translates to:
  /// **'Hold'**
  String get taskStatusHold;

  /// No description provided for @taskStatusClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get taskStatusClosed;

  /// No description provided for @equipmentListSubtitle.
  ///
  /// In en, this message translates to:
  /// **'All equipment assigned to your companies'**
  String get equipmentListSubtitle;

  /// No description provided for @amcRenewalsDue.
  ///
  /// In en, this message translates to:
  /// **'AMC Renewals Due'**
  String get amcRenewalsDue;

  /// No description provided for @viewAll.
  ///
  /// In en, this message translates to:
  /// **'View all'**
  String get viewAll;

  /// No description provided for @expiredDaysAgo.
  ///
  /// In en, this message translates to:
  /// **'Expired {days} day(s) ago'**
  String expiredDaysAgo(Object days);

  /// No description provided for @expiresInDays.
  ///
  /// In en, this message translates to:
  /// **'Expires in {days} days'**
  String expiresInDays(Object days);

  /// No description provided for @expiresInDay.
  ///
  /// In en, this message translates to:
  /// **'Expires in 1 day'**
  String get expiresInDay;

  /// No description provided for @uploadImage.
  ///
  /// In en, this message translates to:
  /// **'Upload Image'**
  String get uploadImage;

  /// No description provided for @gallery.
  ///
  /// In en, this message translates to:
  /// **'Gallery'**
  String get gallery;

  /// No description provided for @camera.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get camera;

  /// No description provided for @pleaseSelectCompany.
  ///
  /// In en, this message translates to:
  /// **'Please select a company'**
  String get pleaseSelectCompany;

  /// No description provided for @pleaseSelectBranch.
  ///
  /// In en, this message translates to:
  /// **'Please select a branch'**
  String get pleaseSelectBranch;

  /// No description provided for @pleaseSelectEquipment.
  ///
  /// In en, this message translates to:
  /// **'Please select equipment'**
  String get pleaseSelectEquipment;

  /// No description provided for @closeItBeforeRaisingAnother.
  ///
  /// In en, this message translates to:
  /// **'Close it before raising another.'**
  String get closeItBeforeRaisingAnother;

  /// No description provided for @pleaseChooseIssueType.
  ///
  /// In en, this message translates to:
  /// **'Please enter issue type'**
  String get pleaseChooseIssueType;

  /// No description provided for @pleaseEnterSubject.
  ///
  /// In en, this message translates to:
  /// **'Please enter a subject'**
  String get pleaseEnterSubject;

  /// No description provided for @taskNoLongerAvailable.
  ///
  /// In en, this message translates to:
  /// **'This task is no longer available'**
  String get taskNoLongerAvailable;

  /// No description provided for @taskUpdatedSuccessfully.
  ///
  /// In en, this message translates to:
  /// **'Task updated successfully'**
  String get taskUpdatedSuccessfully;

  /// No description provided for @pleaseSignInAgain.
  ///
  /// In en, this message translates to:
  /// **'Please sign in again'**
  String get pleaseSignInAgain;

  /// No description provided for @taskCreatedSuccessfully.
  ///
  /// In en, this message translates to:
  /// **'Task created successfully'**
  String get taskCreatedSuccessfully;

  /// No description provided for @issueType.
  ///
  /// In en, this message translates to:
  /// **'Issue Type'**
  String get issueType;

  /// No description provided for @subject.
  ///
  /// In en, this message translates to:
  /// **'Subject'**
  String get subject;

  /// No description provided for @enterSubject.
  ///
  /// In en, this message translates to:
  /// **'Enter subject'**
  String get enterSubject;

  /// No description provided for @description.
  ///
  /// In en, this message translates to:
  /// **'Description'**
  String get description;

  /// No description provided for @enterDescription.
  ///
  /// In en, this message translates to:
  /// **'Enter description'**
  String get enterDescription;

  /// No description provided for @reset.
  ///
  /// In en, this message translates to:
  /// **'Reset'**
  String get reset;

  /// No description provided for @branch.
  ///
  /// In en, this message translates to:
  /// **'Branch'**
  String get branch;

  /// No description provided for @location.
  ///
  /// In en, this message translates to:
  /// **'Location'**
  String get location;

  /// No description provided for @equipment.
  ///
  /// In en, this message translates to:
  /// **'Equipment'**
  String get equipment;

  /// No description provided for @taskInformation.
  ///
  /// In en, this message translates to:
  /// **'Task Information'**
  String get taskInformation;

  /// No description provided for @provideBasicDetailsOfTask.
  ///
  /// In en, this message translates to:
  /// **'Provide basic details of the Task'**
  String get provideBasicDetailsOfTask;

  /// No description provided for @noIssueTypesAvailable.
  ///
  /// In en, this message translates to:
  /// **'No issue types available'**
  String get noIssueTypesAvailable;

  /// No description provided for @noBranchesAvailable.
  ///
  /// In en, this message translates to:
  /// **'No branches available'**
  String get noBranchesAvailable;

  /// No description provided for @createTaskTitle.
  ///
  /// In en, this message translates to:
  /// **'Create Task'**
  String get createTaskTitle;

  /// No description provided for @updateTaskTitle.
  ///
  /// In en, this message translates to:
  /// **'Update Task'**
  String get updateTaskTitle;

  /// No description provided for @addTaskTitle.
  ///
  /// In en, this message translates to:
  /// **'Add Task'**
  String get addTaskTitle;

  /// No description provided for @editTaskTitle.
  ///
  /// In en, this message translates to:
  /// **'Edit Task'**
  String get editTaskTitle;

  /// No description provided for @searchEquipment.
  ///
  /// In en, this message translates to:
  /// **'Search by name, serial number, location...'**
  String get searchEquipment;

  /// No description provided for @noEquipmentFound.
  ///
  /// In en, this message translates to:
  /// **'No equipment found.'**
  String get noEquipmentFound;

  /// No description provided for @couldNotLoadEquipment.
  ///
  /// In en, this message translates to:
  /// **'Could not load equipment'**
  String get couldNotLoadEquipment;

  /// No description provided for @selectLanguage.
  ///
  /// In en, this message translates to:
  /// **'Select Language'**
  String get selectLanguage;

  /// No description provided for @quickActions.
  ///
  /// In en, this message translates to:
  /// **'Quick Actions'**
  String get quickActions;

  /// No description provided for @addCompany.
  ///
  /// In en, this message translates to:
  /// **'Add Company'**
  String get addCompany;

  /// No description provided for @searchTasks.
  ///
  /// In en, this message translates to:
  /// **'Search Tasks'**
  String get searchTasks;

  /// No description provided for @allTasks.
  ///
  /// In en, this message translates to:
  /// **'All Tasks'**
  String get allTasks;

  /// No description provided for @report.
  ///
  /// In en, this message translates to:
  /// **'Report'**
  String get report;

  /// No description provided for @reassign.
  ///
  /// In en, this message translates to:
  /// **'Reassign'**
  String get reassign;

  /// No description provided for @createdAt.
  ///
  /// In en, this message translates to:
  /// **'Created At'**
  String get createdAt;

  /// No description provided for @taskDetails.
  ///
  /// In en, this message translates to:
  /// **'Task Details'**
  String get taskDetails;

  /// No description provided for @companyInformation.
  ///
  /// In en, this message translates to:
  /// **'Company Information'**
  String get companyInformation;

  /// No description provided for @contactInformation.
  ///
  /// In en, this message translates to:
  /// **'Contact Information'**
  String get contactInformation;

  /// No description provided for @actions.
  ///
  /// In en, this message translates to:
  /// **'Actions'**
  String get actions;

  /// No description provided for @edit.
  ///
  /// In en, this message translates to:
  /// **'Edit'**
  String get edit;

  /// No description provided for @name.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get name;

  /// No description provided for @raisedBy.
  ///
  /// In en, this message translates to:
  /// **'Raised By'**
  String get raisedBy;

  /// No description provided for @assignedTo.
  ///
  /// In en, this message translates to:
  /// **'Assigned To'**
  String get assignedTo;

  /// No description provided for @acceptedBy.
  ///
  /// In en, this message translates to:
  /// **'Accepted By'**
  String get acceptedBy;

  /// No description provided for @engineerMobile.
  ///
  /// In en, this message translates to:
  /// **'Engineer Mobile'**
  String get engineerMobile;

  /// No description provided for @ticketId.
  ///
  /// In en, this message translates to:
  /// **'Ticket ID'**
  String get ticketId;

  /// No description provided for @serviceType.
  ///
  /// In en, this message translates to:
  /// **'Service Type'**
  String get serviceType;

  /// No description provided for @serviceEngineer.
  ///
  /// In en, this message translates to:
  /// **'Service Engineer'**
  String get serviceEngineer;

  /// No description provided for @equipmentSerialNo.
  ///
  /// In en, this message translates to:
  /// **'Equipment S.No'**
  String get equipmentSerialNo;

  /// No description provided for @lastUpdatedOn.
  ///
  /// In en, this message translates to:
  /// **'Last Updated on'**
  String get lastUpdatedOn;

  /// No description provided for @myProfile.
  ///
  /// In en, this message translates to:
  /// **'My Profile'**
  String get myProfile;

  /// No description provided for @accountInformation.
  ///
  /// In en, this message translates to:
  /// **'Account Information'**
  String get accountInformation;

  /// No description provided for @fullName.
  ///
  /// In en, this message translates to:
  /// **'Full Name'**
  String get fullName;

  /// No description provided for @emailAddress.
  ///
  /// In en, this message translates to:
  /// **'Email Address'**
  String get emailAddress;

  /// No description provided for @mobileNumber.
  ///
  /// In en, this message translates to:
  /// **'Mobile Number'**
  String get mobileNumber;

  /// No description provided for @roleDesignation.
  ///
  /// In en, this message translates to:
  /// **'Role / Designation'**
  String get roleDesignation;

  /// No description provided for @addPhoto.
  ///
  /// In en, this message translates to:
  /// **'Add Photo'**
  String get addPhoto;

  /// No description provided for @changePhoto.
  ///
  /// In en, this message translates to:
  /// **'Change Photo'**
  String get changePhoto;

  /// No description provided for @removePhoto.
  ///
  /// In en, this message translates to:
  /// **'Remove Photo'**
  String get removePhoto;

  /// No description provided for @companyProfile.
  ///
  /// In en, this message translates to:
  /// **'Company Profile'**
  String get companyProfile;

  /// No description provided for @myTasksHistory.
  ///
  /// In en, this message translates to:
  /// **'My Tasks History'**
  String get myTasksHistory;

  /// No description provided for @myServiceHistory.
  ///
  /// In en, this message translates to:
  /// **'My Service History'**
  String get myServiceHistory;

  /// No description provided for @manageEmployees.
  ///
  /// In en, this message translates to:
  /// **'Manage Employees'**
  String get manageEmployees;

  /// No description provided for @editProfile.
  ///
  /// In en, this message translates to:
  /// **'Edit Profile'**
  String get editProfile;

  /// No description provided for @chooseFromGallery.
  ///
  /// In en, this message translates to:
  /// **'Choose from Gallery'**
  String get chooseFromGallery;

  /// No description provided for @takeAPhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a Photo'**
  String get takeAPhoto;

  /// No description provided for @total.
  ///
  /// In en, this message translates to:
  /// **'Total'**
  String get total;

  /// No description provided for @unread.
  ///
  /// In en, this message translates to:
  /// **'Unread'**
  String get unread;

  /// No description provided for @read.
  ///
  /// In en, this message translates to:
  /// **'Read'**
  String get read;

  /// No description provided for @markAllAsRead.
  ///
  /// In en, this message translates to:
  /// **'Mark All as Read'**
  String get markAllAsRead;

  /// No description provided for @searchNotifications.
  ///
  /// In en, this message translates to:
  /// **'Search notifications...'**
  String get searchNotifications;
}

class _AppLocalizationsDelegate
    extends LocalizationsDelegate<AppLocalizations> {
  const _AppLocalizationsDelegate();

  @override
  Future<AppLocalizations> load(Locale locale) {
    return SynchronousFuture<AppLocalizations>(lookupAppLocalizations(locale));
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['en', 'hi', 'ta', 'te'].contains(locale.languageCode);

  @override
  bool shouldReload(_AppLocalizationsDelegate old) => false;
}

AppLocalizations lookupAppLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'en':
      return AppLocalizationsEn();
    case 'hi':
      return AppLocalizationsHi();
    case 'ta':
      return AppLocalizationsTa();
    case 'te':
      return AppLocalizationsTe();
  }

  throw FlutterError(
      'AppLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
      'an issue with the localizations generation tool. Please file an issue '
      'on GitHub with a reproducible sample app and the gen-l10n configuration '
      'that was used.');
}
