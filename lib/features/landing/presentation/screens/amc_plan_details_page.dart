import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/routes.dart';
import '../sections/landing_site_header.dart';
import '../sections/services/services_bottom_sections.dart';
import '../sections/services/services_common.dart';
import '../widgets/book_repair_dialog.dart';
import '../widgets/web_login_popup.dart';

class AmcPlanDetailsPage extends StatelessWidget {
  const AmcPlanDetailsPage({super.key, required this.planSlug});

  final String planSlug;

  static const Map<String, _AmcPlanDetails> _plans = {
    'basic': _AmcPlanDetails(
      name: 'Basic Plan',
      overview: 'A foundational plan focused on routine inspections, basic '
          'servicing, and priority support for covered equipment.',
      features: [
        _AmcPlanBadge(
          icon: Icons.verified_user_outlined,
          label: 'Routine inspections',
        ),
        _AmcPlanBadge(
          icon: Icons.build_outlined,
          label: 'Basic servicing',
        ),
        _AmcPlanBadge(
          icon: Icons.bolt_rounded,
          label: 'Priority support',
        ),
      ],
      services: [
        _AmcPlanFeature(
          icon: Icons.search_rounded,
          title: 'Routine Inspections',
          description:
              'Routine checks help identify developing operating issues and '
              'maintenance needs in covered equipment.',
        ),
        _AmcPlanFeature(
          icon: Icons.build_outlined,
          title: 'Basic Servicing',
          description: 'Core servicing tasks are carried out for the equipment '
              'included in the agreed plan scope.',
        ),
        _AmcPlanFeature(
          icon: Icons.support_agent_outlined,
          title: 'Priority Support',
          description:
              'Support requests for covered equipment receive priority '
              "handling under the plan's agreed arrangements.",
        ),
      ],
    ),
    'standard': _AmcPlanDetails(
      name: 'Standard Plan',
      overview: 'A broader maintenance plan that combines preventive care with '
          'support for urgent faults and clear maintenance records.',
      features: [
        _AmcPlanBadge(
          icon: Icons.event_repeat_outlined,
          label: 'Preventive maintenance',
        ),
        _AmcPlanBadge(
          icon: Icons.emergency_outlined,
          label: 'Emergency repair support',
        ),
        _AmcPlanBadge(
          icon: Icons.fact_check_outlined,
          label: 'Compliance checks',
        ),
        _AmcPlanBadge(
          icon: Icons.description_outlined,
          label: 'Detailed reports',
        ),
      ],
      services: [
        _AmcPlanFeature(
          icon: Icons.event_repeat_outlined,
          title: 'Preventive Maintenance',
          description: 'Planned maintenance for covered equipment helps reduce '
              'avoidable interruptions and supports reliable operation.',
        ),
        _AmcPlanFeature(
          icon: Icons.emergency_outlined,
          title: 'Emergency Repair Support',
          description: 'Support for urgent faults affecting covered equipment, '
              'according to the agreed service scope and response terms.',
        ),
        _AmcPlanFeature(
          icon: Icons.fact_check_outlined,
          title: 'Compliance Checks',
          description: 'Checks and records address applicable requirements for '
              'equipment included in the agreed scope.',
        ),
        _AmcPlanFeature(
          icon: Icons.description_outlined,
          title: 'Detailed Reports',
          description:
              'Reports summarize completed work, observations, and any '
              'recommended follow-up.',
        ),
      ],
    ),
    'premium': _AmcPlanDetails(
      name: 'Premium Plan',
      overview:
          'The most comprehensive option, combining Standard Plan features '
          'with round-the-clock priority support and a more tailored service '
          'arrangement.',
      features: [
        _AmcPlanBadge(
          icon: Icons.checklist_rounded,
          label: 'All Standard features',
        ),
        _AmcPlanBadge(
          icon: Icons.support_agent_outlined,
          label: '24/7 priority support',
        ),
        _AmcPlanBadge(
          icon: Icons.engineering_outlined,
          label: 'Dedicated engineer',
        ),
        _AmcPlanBadge(
          icon: Icons.upgrade_outlined,
          label: 'Equipment upgrades',
        ),
        _AmcPlanBadge(
          icon: Icons.tune_rounded,
          label: 'Customized service plans',
        ),
      ],
      services: [
        _AmcPlanFeature(
          icon: Icons.checklist_rounded,
          title: 'All Standard Features',
          description:
              'Includes preventive maintenance, emergency repair support, '
              'compliance checks, and detailed reports.',
        ),
        _AmcPlanFeature(
          icon: Icons.support_agent_outlined,
          title: '24/7 Priority Support',
          description:
              'Priority support is available around the clock for covered '
              'service requests.',
        ),
        _AmcPlanFeature(
          icon: Icons.engineering_outlined,
          title: 'Dedicated Engineer',
          description:
              'A dedicated engineering resource coordinates service needs '
              'for the covered equipment.',
        ),
        _AmcPlanFeature(
          icon: Icons.upgrade_outlined,
          title: 'Equipment Upgrades',
          description:
              'Support with planning equipment upgrades based on operational '
              'requirements.',
        ),
        _AmcPlanFeature(
          icon: Icons.tune_rounded,
          title: 'Customized Service Plans',
          description:
              'Service priorities and coverage are tailored to the site and '
              'its equipment.',
        ),
      ],
    ),
  };

  String get _plansLocation => Uri(
        path: Routes.services,
        queryParameters: {
          Routes.servicesSectionQuery: Routes.servicesPlansSection,
        },
      ).toString();

  @override
  Widget build(BuildContext context) {
    final plan = _plans[planSlug];

    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        children: [
          LandingSiteHeader(
            onHome: () => context.go(Routes.home),
            onServices: () => context.go(_plansLocation),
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
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (plan == null)
                    SvcSection(
                      color: SvcColors.sectionMint,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SvcButton(
                            label: 'Back to AMC Plans',
                            showArrow: false,
                            variant: SvcButtonVariant.outline,
                            onTap: () => context.go(_plansLocation),
                          ),
                          const SizedBox(height: 32),
                          const SvcHeading(title: 'AMC plan not found'),
                        ],
                      ),
                    )
                  else ...[
                    SvcSection(
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(0xFFE9F5EC),
                            Color(0xFFF2F8F3),
                            Color(0xFFE2F1E6),
                          ],
                          stops: [0, 0.68, 1],
                        ),
                      ),
                      vertical: 44,
                      child: _AmcPlanHero(
                        plan: plan,
                        onBack: () => context.go(_plansLocation),
                      ),
                    ),
                    SvcSection(
                      color: Colors.white,
                      vertical: 52,
                      child: _AmcIncludedServices(plan: plan),
                    ),
                    SvcSection(
                      color: SvcColors.primaryDeep,
                      vertical: 48,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SvcHeading(
                            title: 'Discuss your AMC plan.',
                            light: true,
                            size: 30,
                          ),
                          const SizedBox(height: 10),
                          const SvcBody(
                            'Talk with Evergreen about service for your '
                            'equipment and site.',
                            light: true,
                          ),
                          const SizedBox(height: 24),
                          Wrap(
                            spacing: 12,
                            runSpacing: 12,
                            children: [
                              SvcButton(
                                label: 'Book a repair',
                                variant: SvcButtonVariant.white,
                                onTap: () => showBookRepairDialog(context),
                              ),
                              SvcButton(
                                label: 'Contact us',
                                variant: SvcButtonVariant.outlineLight,
                                onTap: () => context.push(Routes.contact),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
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

class _AmcPlanHero extends StatelessWidget {
  const _AmcPlanHero({
    required this.plan,
    required this.onBack,
  });

  final _AmcPlanDetails plan;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final mobile = width < 768;
    final tablet = width >= 768 && width < 1100;
    final titleSize = mobile
        ? 38.0
        : tablet
            ? 48.0
            : 56.0;

    final textContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SvcButton(
          label: 'Back to AMC Plans',
          showArrow: false,
          variant: SvcButtonVariant.outline,
          onTap: onBack,
        ),
        const SizedBox(height: 32),
        const SvcEyebrow('AMC plan details'),
        const SizedBox(height: 14),
        Text.rich(
          TextSpan(
            style: svcText(
              size: titleSize,
              weight: FontWeight.w800,
              height: 1.08,
              letterSpacing: -1.8,
              color: SvcColors.text,
            ),
            children: _planTitleSpans(plan.name),
          ),
        ),
        const SizedBox(height: 16),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: SvcBody(plan.overview, size: mobile ? 15 : 17),
        ),
        if (plan.features.isNotEmpty) ...[
          const SizedBox(height: 22),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              for (final feature in plan.features)
                _AmcFeatureBadge(feature: feature),
            ],
          ),
        ],
      ],
    );

    final stacked = width < 1100;
    final content = stacked
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              textContent,
              const SizedBox(height: 20),
              const Center(child: _AmcApplianceArtwork()),
            ],
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(flex: 6, child: textContent),
              const SizedBox(width: 24),
              const Expanded(
                flex: 5,
                child: _AmcApplianceArtwork(),
              ),
            ],
          );

    return Stack(
      clipBehavior: Clip.hardEdge,
      children: [
        Positioned(
          top: -105,
          left: -105,
          child: Container(
            width: 230,
            height: 230,
            decoration: BoxDecoration(
              color: const Color(0xFF9CD9A8).withValues(alpha: 0.22),
              shape: BoxShape.circle,
            ),
          ),
        ),
        content,
      ],
    );
  }

  List<InlineSpan> _planTitleSpans(String name) {
    final separator = name.lastIndexOf(' ');
    if (separator < 0) {
      return [TextSpan(text: name)];
    }
    return [
      TextSpan(text: '${name.substring(0, separator)} '),
      TextSpan(
        text: name.substring(separator + 1),
        style: const TextStyle(color: SvcColors.primary),
      ),
    ];
  }
}

class _AmcApplianceArtwork extends StatelessWidget {
  const _AmcApplianceArtwork();

  @override
  Widget build(BuildContext context) {
    const applianceImages = [
      'assets/images/landing/amc_hero_refrigerator.webp',
      'assets/images/landing/amc_hero_mixer.webp',
      'assets/images/landing/amc_hero_range.webp',
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        final width =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 520.0;
        final height = (width * 0.66).clamp(250.0, 360.0).toDouble();
        final circleSize = (width * 0.64).clamp(200.0, 330.0).toDouble();

        return SizedBox(
          width: width,
          height: height,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned(
                right: width * 0.07,
                top: 0,
                child: Container(
                  width: circleSize,
                  height: circleSize,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFFD2F2AF),
                        Color(0xFF8FDEB5),
                      ],
                    ),
                  ),
                ),
              ),
              Positioned(
                left: width * 0.035,
                bottom: height * 0.08,
                child: Container(
                  width: width * 0.19,
                  height: width * 0.19,
                  decoration: BoxDecoration(
                    color: const Color(0xFFB5E9BF).withValues(alpha: 0.9),
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              Positioned(
                left: width * 0.025,
                right: width * 0.025,
                bottom: height * 0.035,
                height: height * 0.82,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final image in applianceImages)
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Container(
                            decoration: BoxDecoration(
                              border: Border.all(
                                color: const Color(0xFFD8EBDD),
                              ),
                              borderRadius: BorderRadius.circular(16),
                              boxShadow: [
                                BoxShadow(
                                  color: const Color(0xFF174D2D)
                                      .withValues(alpha: 0.12),
                                  blurRadius: 16,
                                  offset: const Offset(0, 8),
                                ),
                              ],
                            ),
                            child: ClipRRect(
                              borderRadius: BorderRadius.circular(15),
                              child: Image.asset(
                                image,
                                fit: BoxFit.cover,
                                filterQuality: FilterQuality.high,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _AmcFeatureBadge extends StatelessWidget {
  const _AmcFeatureBadge({required this.feature});

  final _AmcPlanBadge feature;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: SvcColors.primary.withValues(alpha: 0.12)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x120B3B1E),
            blurRadius: 10,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(feature.icon, size: 18, color: SvcColors.primary),
          const SizedBox(width: 8),
          Text(
            feature.label,
            style: svcText(
              size: 12,
              weight: FontWeight.w700,
              color: SvcColors.primary,
            ),
          ),
        ],
      ),
    );
  }
}

class _AmcIncludedServices extends StatelessWidget {
  const _AmcIncludedServices({required this.plan});

  final _AmcPlanDetails plan;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        RichText(
          textAlign: TextAlign.start,
          text: TextSpan(
            text: 'Included ',
            style: svcText(
              size: SvcLayout.isMobile(context) ? 28 : 34,
              weight: FontWeight.w800,
              height: 1.12,
              letterSpacing: -1,
            ),
            children: const [
              TextSpan(
                text: 'services',
                style: TextStyle(color: SvcColors.primary),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        SvcGrid(
          columns: svcColumns(
            context,
            desktop: 2,
            tablet: 2,
            mobile: 1,
          ),
          spacing: 18,
          runSpacing: 18,
          children: [
            for (final service in plan.services)
              Container(
                constraints: const BoxConstraints(minHeight: 116),
                padding: const EdgeInsets.all(20),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: SvcColors.primary.withValues(alpha: 0.14),
                  ),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0x100B3B1E),
                      blurRadius: 18,
                      offset: Offset(0, 7),
                    ),
                  ],
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: SvcColors.mintStrong,
                        borderRadius: BorderRadius.circular(13),
                      ),
                      child: Icon(
                        service.icon,
                        size: 28,
                        color: SvcColors.primary,
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            service.title,
                            style: svcText(
                              size: 15,
                              weight: FontWeight.w800,
                            ),
                          ),
                          const SizedBox(height: 8),
                          SvcBody(service.description, size: 13),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _AmcPlanDetails {
  const _AmcPlanDetails({
    required this.name,
    required this.overview,
    required this.features,
    required this.services,
  });

  final String name;
  final String overview;
  final List<_AmcPlanBadge> features;
  final List<_AmcPlanFeature> services;
}

class _AmcPlanBadge {
  const _AmcPlanBadge({
    required this.icon,
    required this.label,
  });

  final IconData icon;
  final String label;
}

class _AmcPlanFeature {
  const _AmcPlanFeature({
    required this.icon,
    required this.title,
    required this.description,
  });

  final IconData icon;
  final String title;
  final String description;
}
