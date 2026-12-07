import { useEffect, useEffectEvent, useMemo } from "react";
import type { FC } from "react";
import { useTranslation } from "react-i18next";
import { useLocation } from "react-router";

import type { User } from "~/api/user";
import { cssVariableHex } from "~/colors";
import { homieMode } from "~/features";
import { useBackClaimed } from "~/hooks/use-back-button";
import { useBreakpoint } from "~/hooks/use-breakpoint";
import { useHasConversations } from "~/hooks/use-conversations";
import { goUp, knownInTab, previousInTab, useUpTarget } from "~/hooks/use-history-tabs";
import { restoreScroll, useTabMemory } from "~/hooks/use-tab-memory";
import { useUnreadConversations } from "~/hooks/use-unread-conversations";
import { replaceLanguage, useLocale, useMatch, useNavigate } from "~/i18n";
import { intlLocale } from "~/i18n/languages";
import { NativeNavigationPlugin } from "~/native-navigation";
import type { Corners, Fold, Layout, NativeNavigationTab, SideBar, TopCorners } from "~/native-navigation";
import { urls } from "~/urls";

// Where a corner status bar ends. When it fits in the top safe area, headers move up level with
// it, using --status-bar-inset-top in place of the top safe area.
function setTopCorners({ bottom, height }: TopCorners) {
	const { style } = document.body;
	const set = (property: string, value: string | undefined) => value === undefined
		? style.removeProperty(property)
		: style.setProperty(property, value);

	set("--status-bar-bottom", bottom === undefined ? undefined : `${bottom}px`);
	set("--status-bar-height", height === undefined ? undefined : `${height}px`);
	set("--status-bar-inset-top", height === undefined ? undefined : `calc(${height}px / 2 - 1.5rem)`);
}

// Splits the panes down the middle of the fold, so each fills its own half.
function setFold({ x, width }: Fold) {
	const { style } = document.body;

	if (x === undefined || width === undefined) {
		style.removeProperty("--split-list-width");
		return;
	}

	style.setProperty("--split-list-width", `calc(${x + width / 2}px - var(--content-inset-left, 0px))`);
}

// Content along the top keeps clear of a status bar in that corner. Above a vertical tab bar the
// top of its column is free, so content can run into it, short of the screen's corner. Elsewhere it
// keeps to the safe area and clear of the corner.
function setTopClearance(topCorners: TopCorners, sideBar: SideBar, corners: Corners) {
	const { style } = document.body;
	const barSide = sideBar.x === undefined ? undefined : sideBar.x < window.innerWidth / 2 ? "left" : "right";

	for (const side of ["left", "right"] as const) {
		const property = `--top-clearance-${side}`;
		const statusBar = topCorners[side];
		const corner = corners[side] ?? 0;

		if (statusBar) style.setProperty(property, `${statusBar}px`);
		else if (barSide === side) style.setProperty(property, `${corner}px`);
		else if (corner) style.setProperty(property, `calc(var(--content-inset-${side}) + ${corner}px)`);
		else style.removeProperty(property);

		// Extra room for content that runs up to the curved top corner.
		if (!statusBar && corner) style.setProperty(`--corner-gap-${side}`, "0.5rem");
		else style.removeProperty(`--corner-gap-${side}`);
	}
}

// Restored if an up swipe is cancelled.
let leavingScroll: number | undefined;
let returningScroll: number | undefined;

const withoutLocale = (to: string) => replaceLanguage(to, null).pathname;

function setLayout({ topCorners: reportedTopCorners, fold, sideBar, bottomBar, corners }: Layout) {
	// Older builds report iPhone's status bar on iOS 27.2, which spans the whole top edge, as a
	// corner one.
	const topCorners = (reportedTopCorners.left ?? 0) + (reportedTopCorners.right ?? 0) >= window.innerWidth
		? {}
		: reportedTopCorners;

	setTopCorners(topCorners);
	setTopClearance(topCorners, sideBar, corners);
	setFold(fold);

	const { style } = document.body;
	if (sideBar.top === undefined) style.removeProperty("--side-bar-top");
	else style.setProperty("--side-bar-top", `${sideBar.top}px`);

	// The bottom safe area holds the tab bar here, not just the home indicator, so content that pads
	// itself into it keeps this much clear of the bar.
	if (bottomBar.top === undefined) {
		delete document.body.dataset.tabBarBottom;
		style.removeProperty("--tab-bar-gap");
	}
	else {
		document.body.dataset.tabBarBottom = "";
		style.setProperty("--tab-bar-gap", "1rem");
	}
}

interface Tab extends NativeNavigationTab {
	href: string;
}

const NativeTabs: FC<{ tabs: Array<Tab>; selected?: string }> = ({ tabs, selected }) => {
	const navigate = useNavigate();
	const location = useLocation();
	const backClaimed = useBackClaimed();
	const tabRoot = tabs.some(({ id, href }) => id === selected && replaceLanguage(location, null).pathname === withoutLocale(href));

	const upTarget = useUpTarget();

	// Swipes stay within the tab and are off while an overlay is open. Pages opened from another tab
	// swipe up to their parent instead.
	useEffect(() => {
		const back = !backClaimed && !tabRoot && knownInTab(-1);
		const up = !back && !backClaimed && !tabRoot && upTarget && !previousInTab() ? withoutLocale(upTarget) : undefined;
		void NativeNavigationPlugin.swipe({ back, forward: !backClaimed && knownInTab(1), up }).catch(() => {});
	}, [location, tabRoot, backClaimed, upTarget]);

	useEffect(() => {
		if (returningScroll === undefined) return;
		void restoreScroll(returningScroll);
		returningScroll = undefined;
	}, [location]);

	// Homie Mode's theme follows the route, so the selection changing covers it.
	useEffect(() => {
		const tint = cssVariableHex("--theme-2");
		void NativeNavigationPlugin.update({ visible: true, selected, tabs, tint })
			.then(setLayout);
	}, [selected, tabs]);

	useEffect(() => {
		document.body.dataset.nativeNavigation = "";

		return () => {
			delete document.body.dataset.nativeNavigation;
			setLayout({ topCorners: {}, fold: {}, sideBar: {}, bottomBar: {}, corners: {} });
			void NativeNavigationPlugin.update({ visible: false });
			void NativeNavigationPlugin.swipe({ back: false, forward: false }).catch(() => {});
		};
	}, []);

	const select = useTabMemory(tabs, selected);
	const onSelect = useEffectEvent(({ id }: { id: string }) => select(id));
	const onUpStart = useEffectEvent((to: string) => {
		leavingScroll = window.scrollY;
		goUp(to);
	});
	const onUpCancel = useEffectEvent(() => {
		if (leavingScroll === undefined) return;
		returningScroll = leavingScroll;
		leavingScroll = undefined;
		void navigate(1);
	});

	useEffect(() => {
		const listeners = [
			NativeNavigationPlugin.addListener("select", (event) => onSelect(event)),
			NativeNavigationPlugin.addListener("layout", setLayout),
			NativeNavigationPlugin.addListener("upStart", ({ to }) => onUpStart(to)),
			NativeNavigationPlugin.addListener("upCancel", () => onUpCancel())
		];
		return () => void Promise.all(listeners.map((listener) => listener.then((handle) => handle.remove())));
	}, []);

	// Takes the web navigation's place in the layout, reserving the inset that pages don't already
	// pad for: the tab bar at the bottom on phones, and whatever's above the desktop layout. Not a
	// scroll anchor, as it comes before the page in the DOM.
	return (
		<div className="order-last h-(--safe-area-inset-bottom,0rem) shrink-0 [overflow-anchor:none] split:hidden desktop:order-0 desktop:block desktop:h-(--safe-area-inset-top,0rem) desktop:[[data-banner]~&]:hidden" />
	);
};

export const NativeNavigation: FC<{ user: User }> = ({ user }) => {
	const { t } = useTranslation();
	const [locale] = useLocale();
	const isDesktop = useBreakpoint("desktop");
	const wide = useBreakpoint("split");
	const hasConversations = useHasConversations({ enabled: !user.deactivated_at });
	const split = wide && hasConversations;

	const { unreadConversations, loadedAllUnreadConversations } = useUnreadConversations();
	const conversationCount = unreadConversations.length;
	const badge = conversationCount === 0
		? undefined
		: `${new Intl.NumberFormat(intlLocale(locale)).format(conversationCount)}${loadedAllUnreadConversations ? "" : "+"}`;

	const tabs = useMemo(() => [
		{ id: "dates", title: homieMode ? t("dates") : t("browse"), icon: "heart", href: urls.discover("dates") },
		{ id: "homies", title: t("homies"), icon: "peace", href: urls.discover("homies") },
		{ id: "matches", title: t("matches"), icon: "bubble.fill", href: urls.conversations.list(), badge },
		{ id: "settings", title: t("settings"), icon: "gearshape.fill", href: isDesktop ? urls.settings.matchmaking() : urls.settings.list() },
		{ id: "profile", title: t("profile"), icon: "person.crop.circle.fill", href: urls.profile(user.profile?.slug) }
	].filter(({ id }) => (!split || id !== "matches") && (homieMode || id !== "homies")), [t, badge, user.profile?.slug, isDesktop, split]);

	const active: Record<string, boolean> = {
		dates: !!useMatch({ path: urls.discover("dates") }),
		homies: !!useMatch({ path: urls.discover("homies") }),
		matches: !!useMatch({ path: urls.conversations.list(), end: false }),
		profile: !!useMatch({ path: urls.profile(user.profile?.slug) }),
		settings: !!useMatch({ path: urls.settings.list(), end: false })
	};

	return <NativeTabs selected={tabs.find(({ id }) => active[id])?.id} tabs={tabs} />;
};

export const GuestNativeNavigation: FC = () => {
	const { t } = useTranslation();

	const tabs = useMemo(() => [
		{ id: "home", title: t("home"), icon: "house.fill", href: urls.landing },
		{ id: "login", title: t("log_in"), icon: "person.crop.circle.fill", href: urls.login() }
	], [t]);

	return <NativeTabs tabs={tabs} />;
};
