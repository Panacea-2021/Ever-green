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
                      color: SvcColors.sectionMint,
                      vertical: 52,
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
                          const SvcEyebrow('AMC plan details'),
                          const SizedBox(height: 14),
                          SvcHeading(title: plan.name, size: 40),
                          const SizedBox(height: 14),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 760),
                            child: SvcBody(plan.overview, size: 16),
                          ),
                        ],
                      ),
                    ),
                    SvcSection(
                      color: Colors.white,
                      vertical: 48,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SvcHeading(
                            title: 'Included services',
                            size: 30,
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
                                SvcCard(
                                  padding: const EdgeInsets.all(20),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SvcIconBox(
                                        service.icon,
                                        size: 44,
                                        light: true,
                                      ),
                                      const SizedBox(width: 16),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              service.title,
                                              style: svcText(
                                                size: 15,
                                                weight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(height: 8),
                                            SvcBody(
                                              service.description,
                                              size: 13,
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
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

class _AmcPlanDetails {
  const _AmcPlanDetails({
    required this.name,
    required this.overview,
    required this.services,
  });

  final String name;
  final String overview;
  final List<_AmcPlanFeature> services;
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
