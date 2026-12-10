import { useTranslation } from "react-i18next";
import invariant from "tiny-invariant";

import * as brand from "~/brand";
import { InlineLink } from "~/components/inline-link";
import { ModelCard } from "~/components/model-card";
import { PolicyDates } from "~/components/policy-dates";
import { i18n } from "~/i18n";
import { isLocale } from "~/i18n/languages";
import { metaMerge, rootMeta } from "~/meta";
import { urls } from "~/urls";

import type { Route } from "./+types/page";

const superseded = new Date("2026-12-18");

export const meta: Route.MetaFunction = (options) => {
	invariant(isLocale(options.params.locale));
	const t = i18n.getFixedT(options.params.locale);

	return metaMerge([
		...rootMeta(options),
		{ title: t("page_title", { name: t(superseded < new Date() ? "privacy_policy_outdated" : "privacy_policy") }) }
	]);
};

export default function PrivacyPage() {
	const { t } = useTranslation();

	return (
		<ModelCard
			className="w-full select-children desktop:max-w-2xl"
			containerProps={{ className: "gap-4" }}
			title={t(superseded < new Date() ? "privacy_policy_outdated" : "privacy_policy")}
		>
			<PolicyDates
				introduced={new Date("2025-12-04")}
				otherPolicy={urls.resources.privacyPolicy}
				superseded={superseded}
			/>
			<h1 className="text-2xl font-semibold">Who We Are</h1>
			<p>The Data Controller responsible for your personal information is:</p>
			<p>
				ROVR LABS INC. (DBA Flirtual)
				<br />
				6d - 7398 Yonge St, #776
				<br />
				Thornhill, ON, Canada, L4J 8J2
			</p>
			<h1 className="text-2xl font-semibold">Data We Collect and How We Use It</h1>
			<p>
				<strong>Profile Data:</strong>
				{" "}
				To facilitate connecting you with other users, we display the profile information you provide us (such as your display name, profile pictures, bio, and age) to them, and factor some of this information into our matchmaking algorithm. You may voluntarily provide sensitive information (such as your sexuality and location) to be displayed on your profile. You can control the visibility of some profile data in the
				{" "}
				<InlineLink href={urls.settings.privacy}>Privacy Settings</InlineLink>
				.
			</p>
			<p>
				<strong>Account Data:</strong>
				{" "}
				When you sign up, you provide us with account details (such as your email address) to create your account and authenticate you. We use your email to send you transactional notifications and, with your permission, marketing communications.
			</p>
			<p>
				<strong>Message Data:</strong>
				{" "}
				We process the messages you send in order to facilitate communications with other users.
			</p>
			<p>
				<strong>Purchase Data:</strong>
				{" "}
				If you make a purchase, we collect your transaction details (such as subscription type and billing history) to fulfill your order and comply with accounting requirements. We do not store your full payment card details directly; they are processed securely by our payment partners.
			</p>
			<p>
				<strong>Connected Platform Data:</strong>
				{" "}
				If you connect an external account, we collect information from it (such as your Discord ID or VRChat username). We use this data to enable social sign-in, share your connected profile with matches to facilitate communications, display connected content on your profile, or support other integrations.
			</p>
			<p>
				<strong>Verification Data:</strong>
				{" "}
				If you choose to verify your identity or age, or where required by law, we may process your government-issued ID and/or biometric data (such as photo, video, and face geometry) to confirm your identity.
			</p>
			<p>
				<strong>Usage Data:</strong>
				{" "}
				We collect data about how you use our service (such as when you access it, how you navigate and interact with it). We use this data to provide and improve the service.
			</p>
			<p>
				<strong>Technical Data:</strong>
				{" "}
				We collect data from your device (such as IP address, device/browser identifiers, error/crash data, hardware and software information). We use this data to secure your account, customize your experience, and improve our service.
			</p>
			<p>Additionally, we may use the above data to ensure the safety and security of our platform, prevent fraud, provide customer support, and comply with legal requirements. We may use aggregate or anonymized data to promote our service.</p>
			<h1 className="text-2xl font-semibold">Legal Basis for Processing</h1>
			<p>We process your data under the following legal bases:</p>
			<p>
				<strong>Contractual Necessity:</strong>
				{" "}
				To provide our service (such as matchmaking, messaging, and facilitating social interactions).
			</p>
			<p>
				<strong>Legitimate Interest:</strong>
				{" "}
				To ensure the safety and security of our platform, prevent fraud, and analyze usage to improve our service.
			</p>
			<p>
				<strong>Legal Obligation:</strong>
				{" "}
				To comply with valid legal requests and reporting requirements.
			</p>
			<p>
				<strong>Consent:</strong>
				{" "}
				For sensitive personal information you voluntarily provide (such as sexual orientation, precise geolocation, and biometric data) and for marketing communications. You may withdraw this consent at any time in the
				{" "}
				<InlineLink href={urls.settings.list()}>Settings</InlineLink>
				.
			</p>
			<h1 className="text-2xl font-semibold">Automated Profiling</h1>
			<p>We use an automated matchmaking algorithm to suggest compatible users to you, and to suggest your profile to other users. Our algorithm considers factors including matching profile data (such as interest tags, personality similarity, and geographic proximity), recent activity, and whether a user has already expressed interest in your profile. These factors are prioritized according to a combination of our preset values and, in some cases, user-defined weights. Results are filtered based on your preferences and theirs (such as gender, age, and other filters you choose). We do not use profiling to make decisions that produce legal or similarly significant effects on you.</p>
			<h1 className="text-2xl font-semibold">How We Share Data</h1>
			<p>We use trusted third parties to help us provide our services. We share data with them only to the extent necessary for them to perform their specific function. We review third parties we engage with to ensure they have adequate data protection and information security measures in place. We take measures to protect and anonymize data shared with third parties, as appropriate given the nature of the services provided. We do not sell your data.</p>
			<p>
				<strong>Cloud Hosting Services:</strong>
				{" "}
				To provide reliable infrastructure for managing our platform.
			</p>
			<p>
				<strong>In-App Functionality Services:</strong>
				{" "}
				To facilitate key features such as messaging and image hosting.
			</p>
			<p>
				<strong>Billing Services:</strong>
				{" "}
				To manage payments and subscriptions.
			</p>
			<p>
				<strong>Connected Platform Services:</strong>
				{" "}
				To enable social sign-in, display connected information, and facilitate other integrations.
			</p>
			<p>
				<strong>Security and Performance Services:</strong>
				{" "}
				To safeguard our platform and deliver content globally.
			</p>
			<p>
				<strong>Insight and Improvement Services:</strong>
				{" "}
				To analyze usage and technical data in order to improve our service.
			</p>
			<p>
				<strong>Communication Services:</strong>
				{" "}
				To deliver transactional notifications and marketing communications.
			</p>
			<p>
				<strong>Moderation Services:</strong>
				{" "}
				To detect harmful content, and ensure the safety and security of our platform.
			</p>
			<p>
				<strong>Verification Services:</strong>
				{" "}
				To securely verify your identity and age.
			</p>
			<p>
				<strong>IT Services:</strong>
				{" "}
				To assist in business operations, such as ticketing systems for customer support.
			</p>
			<p>
				<strong>Legal Authorities and Safety Organizations:</strong>
				{" "}
				To comply with valid legal requests and reporting requirements.
			</p>
			<h1 className="text-2xl font-semibold">International Data Transfers</h1>
			<p>We are headquartered in Canada. Your data is processed on servers located in the United States, accessed by our global team, and delivered via a global edge network.</p>
			<p>By using Flirtual, you acknowledge that your data may be processed in countries outside your residence (including the US, Canada, and others) to ensure performance and support our business operations.</p>
			<p>For users in the EEA, UK, and Switzerland, we rely on the EU-U.S. Data Privacy Framework, UK Extension to the EU-U.S. Data Privacy Framework, and Swiss-U.S. Data Privacy Framework for transfers to certified US providers; and Standard Contractual Clauses for transfers to other providers or jurisdictions. Canada is recognized by the European Commission as providing an adequate level of data protection.</p>
			<h1 className="text-2xl font-semibold">Your Rights</h1>
			<p>
				<strong>Access, Portability, and To Know</strong>
				: You can view some data directly in the
				{" "}
				<InlineLink href={urls.settings.list()}>Settings</InlineLink>
				. You can request a copy of your data by
				{" "}
				<InlineLink href={urls.resources.privacyEmail}>emailing us</InlineLink>
				.
			</p>
			<p>
				<strong>Rectification and Correction</strong>
				: You can update some data directly in the
				{" "}
				<InlineLink href={urls.settings.list()}>Settings</InlineLink>
				.
			</p>
			<p>
				<strong>Deletion and Erasure</strong>
				: You can delete some specific data directly in the
				{" "}
				<InlineLink href={urls.settings.list()}>Settings</InlineLink>
				. You can also delete your account in the
				{" "}
				<InlineLink href={urls.settings.deleteAccount}>Settings</InlineLink>
				.
			</p>
			<p>
				<strong>Objection and Restriction</strong>
				: You can opt out of some data processing, including sensitive personal information, by deleting it or controlling its visibility directly in the
				{" "}
				<InlineLink href={urls.settings.list()}>Settings</InlineLink>
				. You can opt out of anonymous usage analytics in the
				{" "}
				<InlineLink href={urls.settings.privacy}>Privacy Settings</InlineLink>
				.
			</p>
			<p>
				<strong>Consent Withdrawal</strong>
				: You can withdraw consent you&apos;ve given us directly in the
				{" "}
				<InlineLink href={urls.settings.list()}>Settings</InlineLink>
				. You can also withdraw some device permissions (such as push notification and precise location access) in your device settings.
			</p>
			<p>
				If you cannot access your account, or have any other privacy request, please
				{" "}
				<InlineLink href={urls.resources.privacyEmail}>email us</InlineLink>
				. We will verify your identity and respond within 30 days. We may deny your request if we are unable to verify your identity, if your request is invalid, or if your request may infringe on someone else&apos;s privacy or other rights.
			</p>
			<p>
				If you are a resident of a US state with applicable privacy laws and we deny your request, you may appeal our decision by
				{" "}
				<InlineLink href={urls.resources.privacyEmail}>emailing us</InlineLink>
				. If you are unsatisfied with the result of your appeal, you may contact the Attorney General of your state.
			</p>
			<p>
				If you have any concerns about how we process your data, you have the right to lodge a complaint with the
				{" "}
				<InlineLink href="https://www.priv.gc.ca/">Office of the Privacy Commissioner of Canada</InlineLink>
				{" "}
				or, depending on your jurisdiction, your local data protection authority if you believe your data has not been handled in accordance with the GDPR, CCPA, or other local data privacy regulations:
			</p>
			<p>
				<strong>European Union and European Economic Area:</strong>
				{" "}
				<InlineLink href="https://www.edpb.europa.eu/about-edpb/about-edpb/members_en">Find your national supervisory authority here</InlineLink>
				.
			</p>
			<p>
				<strong>United Kingdom:</strong>
				{" "}
				<InlineLink href="https://ico.org.uk/">Information Commissioner&apos;s Office</InlineLink>
				.
			</p>
			<p>
				<strong>California:</strong>
				{" "}
				<InlineLink href="https://oag.ca.gov/">Attorney General&apos;s Office</InlineLink>
				.
			</p>
			<p>
				<strong>Other jurisdictions:</strong>
				{" "}
				Depending on your location, other data protection laws may grant you similar or additional rights. We encourage you to explore the data protection rights available to you in your jurisdiction, or contact us for more information.
			</p>
			<h1 className="text-2xl font-semibold">How Long We Retain Your Data</h1>
			<p>We retain transaction records, customer support records, and supporting data for 7 years to comply with accounting requirements.</p>
			<p>If you verify your identity or age, your ID and biometric data is deleted immediately after the verification is complete.</p>
			<p>If your account is suspended for violating our terms, we retain limited data necessary to prevent you from opening a new account (such as your email, usernames, IP address, and device/browser identifiers) and moderation records (such as reports, flagged data, and enforcement actions) for as long as necessary to ensure the safety of our platform.</p>
			<p>Otherwise, we retain your data until your account is deleted. If your account remains inactive for two years, we will automatically delete it. If your account is suspended for violating our terms, we will automatically delete it (except the limited safety data described above) after 30 days.</p>
			<p>When your account is deleted or you remove specific data from your profile, it is immediately deleted from our production systems. It may persist in disaster recovery snapshots for up to 7 days before being permanently erased.</p>
			<h1 className="text-2xl font-semibold">Children&apos;s Privacy</h1>
			<p>
				Our service is strictly intended for individuals who are 18 years of age or older. We do not knowingly collect data from minors. If you are aware of someone under the age of 18 who has gained access to our service, please report their profile through the service or
				{" "}
				<InlineLink href={urls.resources.privacyEmail}>contact us</InlineLink>
				.
			</p>
			<h1 className="text-2xl font-semibold">Notice for California Residents</h1>
			<p>We do not sell or share your personal information for cross-context behavioral advertising. We only use your sensitive personal information (such as messages, sexual orientation, precise geolocation, and biometric data) to provide the direct service you have requested.</p>
			<h1 className="text-2xl font-semibold">Contact</h1>
			<p>
				If you have any questions about this privacy policy, you can contact our Data Protection Officer by sending an email to
				{" "}
				<InlineLink href={urls.resources.privacyEmail}>{brand.privacyEmail}</InlineLink>
				.
			</p>
			<p>
				If you find a vulnerability or privacy leak, please report it to us discreetly via
				{" "}
				<InlineLink href={urls.resources.vulnerabilityReport}>GitHub</InlineLink>
				{" "}
				or
				{" "}
				<InlineLink href={urls.resources.privacyEmail}>email</InlineLink>
				.
			</p>
		</ModelCard>
	);
}
