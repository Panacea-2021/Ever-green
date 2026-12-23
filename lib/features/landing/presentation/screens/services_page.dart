import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/routes.dart';
import '../widgets/web_login_popup.dart';
import '../sections/landing_site_header.dart';
import '../sections/services/services_bottom_sections.dart';
import '../sections/services/services_top_sections.dart';
import '../widgets/book_repair_dialog.dart';

/// Evergreen Services page - commercial kitchen services for businesses.
///
/// Sections: header, hero, services grid, equipment, industries, process,
/// why choose us, AMC plans, case studies, testimonials, FAQ, CTA and footer.
class ServicesPage extends StatefulWidget {
  const ServicesPage({super.key, this.initialSection});

  final String? initialSection;

  @override
  State<ServicesPage> createState() => _ServicesPageState();
}

class _ServicesPageState extends State<ServicesPage> {
  final _servicesKey = GlobalKey();
  final _industriesKey = GlobalKey();
  final _processKey = GlobalKey();
  final _whyKey = GlobalKey();
  final _plansKey = GlobalKey();
  final _caseStudiesKey = GlobalKey();
  final _contactKey = GlobalKey();
  final _faqKey = GlobalKey();
  final Map<String, GlobalKey> _serviceCardKeys = {
    'Preventive Maintenance': GlobalKey(),
    'Emergency Repairs': GlobalKey(),
    'Equipment Installation': GlobalKey(),
    'Deep Cleaning & Sanitization': GlobalKey(),
    'AMC & Compliance': GlobalKey(),
  };

  // Not restored from PageStorage, so the page always opens at the top.
  final _scrollController = ScrollController(keepScrollOffset: false);

  @override
  void initState() {
    super.initState();
    _scrollToInitialSection();
  }

  @override
  void didUpdateWidget(covariant ServicesPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialSection != widget.initialSection) {
      _scrollToInitialSection();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToInitialSection() {
    final key = switch (widget.initialSection) {
      Routes.servicesPlansSection => _plansKey,
      Routes.servicesCaseStudiesSection => _caseStudiesKey,
      Routes.servicesFaqSection => _faqKey,
      Routes.servicesPreventiveMaintenanceSection =>
        _serviceCardKeys['Preventive Maintenance'],
      Routes.servicesEmergencyRepairsSection =>
        _serviceCardKeys['Emergency Repairs'],
      Routes.servicesEquipmentInstallationSection =>
        _serviceCardKeys['Equipment Installation'],
      Routes.servicesDeepCleaningSection =>
        _serviceCardKeys['Deep Cleaning & Sanitization'],
      Routes.servicesAmcComplianceSection =>
        _serviceCardKeys['AMC & Compliance'],
      _ => null,
    };
    if (key == null) return;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _scrollTo(key);
    });
  }

  void _scrollTo(GlobalKey key) {
    final target = key.currentContext;
    if (target == null) return;
    Scrollable.ensureVisible(
      target,
      duration: const Duration(milliseconds: 500),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    void toContact() => _scrollTo(_contactKey);

    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          LandingSiteHeader(
            onHome: () {
              while (context.canPop()) {
                context.pop();
              }
              context.go(Routes.home);
            },
            onServices: () => _scrollTo(_servicesKey),
            onIndustries: () => context.push(Routes.industries),
            onAbout: () => context.push(Routes.about),
            onHowItWorks: () => context.push(Routes.howItWorks),
            onContact: () => context.push(Routes.contact),
            onPrivacy: () => context.go(Routes.privacy),
            onBookRepair: () => showBookRepairDialog(context),
            onSignIn: () => showWebLoginPopup(context),
            activeNav: 'Services',
          ),
          Expanded(
            child: SingleChildScrollView(
              controller: _scrollController,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ServicesHero(
                    onBook: () => showWebLoginPopup(context),
                    onAssess: toContact,
                  ),
                  ServicesGridSection(
                    key: _servicesKey,
                    onLearnMore: toContact,
                    cardKeys: _serviceCardKeys,
                  ),
                  const EquipmentSection(),
                  IndustriesSection(key: _industriesKey),
                  ProcessSection(key: _processKey),
                  WhyChooseSection(key: _whyKey),
                  PlansSection(
                    key: _plansKey,
                    onKnowMore: (plan) => context.go(
                      '${Routes.amcPlanDetailsBase}/$plan',
                    ),
                  ),
                  CaseStudiesSection(key: _caseStudiesKey),
                  const TestimonialsSection(),
                  ServicesFaqSection(key: _faqKey),
                  ServicesCtaSection(
                    key: _contactKey,
                    onAssessment: () => showWebLoginPopup(context),
                    onContact: () => context.go(Routes.contact),
                  ),
                  ServicesFooter(
                    onBook: () => showWebLoginPopup(context),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
