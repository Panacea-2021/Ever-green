import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/routes.dart';
import '../widgets/web_login_popup.dart';
import '../landing_theme.dart';
import '../widgets/book_repair_dialog.dart';
import '../widgets/get_estimate_dialog.dart';
import '../sections/hero_section.dart';
import '../sections/home_intro_artwork.dart';
import '../sections/services/services_bottom_sections.dart';
import '../sections/task_steps_section.dart';
import '../sections/technicians_section.dart';
import '../sections/why_choose_us_section.dart';
import '../sections/reviews_section.dart';
import '../sections/faq_section.dart';
import '../sections/download_app_section.dart';
import '../sections/landing_site_header.dart';

/// Evergreen Landing Page — marketing homepage from the Figma Website frame.
class LandingPage extends StatefulWidget {
  const LandingPage({super.key, this.openSearch = false});

  final bool openSearch;

  @override
  State<LandingPage> createState() => _LandingPageState();
}

class _LandingPageState extends State<LandingPage> {
  final _scrollController = ScrollController();
  final _topKey = GlobalKey();
  final _trustedKey = GlobalKey();
  final _howItWorksKey = GlobalKey();
  final _taskStepsKey = GlobalKey();
  final _whyKey = GlobalKey();
  final _faqKey = GlobalKey();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToTop() {
    if (_scrollController.hasClients) {
      _scrollController.animateTo(
        0,
        duration: const Duration(milliseconds: 520),
        curve: Curves.easeOutCubic,
      );
      return;
    }
    _scrollTo(_topKey);
  }

  @override
  void initState() {
    super.initState();
    if (widget.openSearch) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollTo(_faqKey);
      });
    }
  }

  void _scrollTo(GlobalKey key) {
    final target = key.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 520),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: LandingColors.white,
      body: Stack(
        children: [
          SelectionArea(
            child: SingleChildScrollView(
              controller: _scrollController,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  KeyedSubtree(
                    key: _topKey,
                    child: HeroSection(
                      showHeader: false,
                      onHome: _scrollToTop,
                      onServices: () => context.push(Routes.services),
                      onIndustries: () => context.push(Routes.industries),
                      onAbout: () => context.push(Routes.about),
                      onHowItWorks: () => context.push(Routes.howItWorks),
                      onContactUs: () => context.push(Routes.contact),
                      onPrivacy: () => context.go(Routes.privacy),
                      onBookRepair: () => showBookRepairDialog(context),
                      onSignIn: () => showWebLoginPopup(context),
                      onGetEstimate: () => showGetEstimateDialog(context),
                    ),
                  ),
                  KeyedSubtree(
                    key: _trustedKey,
                    child: HomeIntroArtwork(
                      stepsKey: _howItWorksKey,
                      onBookRepair: () => showBookRepairDialog(context),
                      onLearnMore: () => _scrollTo(_howItWorksKey),
                    ),
                  ),
                  KeyedSubtree(
                    key: _taskStepsKey,
                    child: TaskStepsSection(
                      onSeeHowItWorks: () => context.go(Routes.howItWorks),
                    ),
                  ),
                  TechniciansSection(
                    onViewAll: () => context.push(Routes.technicians),
                  ),
                  KeyedSubtree(
                    key: _whyKey,
                    child: const WhyChooseUsSection(),
                  ),
                  const ReviewsSection(),
                  KeyedSubtree(
                    key: _faqKey,
                    child: FaqSection(
                      onContactUs: () => context.push(Routes.contact),
                    ),
                  ),
                  const DownloadAppSection(),
                  ServicesCtaSection(
                    onAssessment: () => showWebLoginPopup(context),
                    onContact: () => context.go(Routes.contact),
                  ),
                  ServicesFooter(
                    onBook: () => showBookRepairDialog(context),
                    onLogoTap: _scrollToTop,
                  ),
                ],
              ),
            ),
          ),
          Positioned(
            top: 0,
            left: 0,
            right: 0,
            child: SafeArea(
              bottom: false,
              child: LandingSiteHeader(
                onHome: _scrollToTop,
                onServices: () => context.push(Routes.services),
                onIndustries: () => context.push(Routes.industries),
                onAbout: () => context.push(Routes.about),
                onHowItWorks: () => context.push(Routes.howItWorks),
                onContact: () => context.push(Routes.contact),
                onPrivacy: () => context.go(Routes.privacy),
                onBookRepair: () => showBookRepairDialog(context),
                onSignIn: () => showWebLoginPopup(context),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
