'use strict';
'require baseclass';
'require rpc';
'require request';
'require ui';

// Inject CSS automatically if not already present in DOM
if (typeof document !== 'undefined' && !document.getElementById('sb-theme-css')) {
	const head = document.head || document.getElementsByTagName('head')[0];
	const cssLink = document.createElement('link');
	cssLink.id = 'sb-theme-css';
	cssLink.rel = 'stylesheet';
	cssLink.type = 'text/css';
	cssLink.href = (typeof L !== 'undefined' && L.resource) ? L.resource('singbox/singbox.css') : '/luci-static/resources/singbox/singbox.css';
	head.appendChild(cssLink);

	// Detect LuCI light vs dark background dynamically across common theme containers
	const syncLuciTheme = function() {
		try {
			const cands = [
				document.getElementById('maincontent'),
				document.querySelector('.main-right'),
				document.body,
				document.documentElement
			];
			let resolved = false;
			for (let i = 0; i < cands.length; i++) {
				if (!cands[i]) continue;
				const bg = window.getComputedStyle(cands[i]).backgroundColor || '';
				const m = bg.match(/rgba?\((\d+),\s*(\d+),\s*(\d+)(?:,\s*([0-9.]+))?/);
				if (m && (!m[4] || parseFloat(m[4]) > 0.1)) {
					const luma = 0.299 * parseInt(m[1], 10) + 0.587 * parseInt(m[2], 10) + 0.114 * parseInt(m[3], 10);
					document.documentElement.classList.toggle('sb-theme-light', luma > 140);
					document.documentElement.classList.toggle('sb-theme-dark', luma <= 140);
					resolved = true;
					break;
				}
			}
			if (!resolved && window.matchMedia) {
				const prefersDark = window.matchMedia('(prefers-color-scheme: dark)').matches;
				document.documentElement.classList.toggle('sb-theme-light', !prefersDark);
				document.documentElement.classList.toggle('sb-theme-dark', prefersDark);
			}
		} catch (e) {}
	};
	if (document.readyState === 'loading') {
		document.addEventListener('DOMContentLoaded', syncLuciTheme);
	} else {
		syncLuciTheme();
	}
	try {
		if (window.matchMedia) {
			const mq = window.matchMedia('(prefers-color-scheme: dark)');
			if (mq && mq.addEventListener) mq.addEventListener('change', syncLuciTheme);
		}
	} catch (e) {}
}

const callStatus = rpc.declare({
	object: 'luci.sbclient',
	method: 'status',
	expect: {}
});

const callAction = rpc.declare({
	object: 'luci.sbclient',
	method: 'action',
	params: ['action'],
	expect: {}
});

const callGetNodes = rpc.declare({
	object: 'luci.sbclient',
	method: 'get_nodes',
	expect: { nodes: [] },
	filter: function(res) {
		if (Array.isArray(res)) return res;
		if (res && Array.isArray(res.nodes)) return res.nodes;
		return [];
	}
});

const callUpdateSub = rpc.declare({
	object: 'luci.sbclient',
	method: 'update_sub',
	params: ['url', 'profile_sec', 'update_route'],
	expect: {}
});

const callUpdateAllSubs = rpc.declare({
	object: 'luci.sbclient',
	method: 'update_all_subs',
	params: ['update_route'],
	expect: {}
});

const callTestLatency = rpc.declare({
	object: 'luci.sbclient',
	method: 'test_latency',
	params: ['tag', 'server', 'port'],
	expect: {}
});

const callGetLogs = rpc.declare({
	object: 'luci.sbclient',
	method: 'get_logs',
	params: ['lines'],
	expect: { logs: [] },
	filter: function(res) {
		if (Array.isArray(res)) return res;
		if (res && Array.isArray(res.logs)) return res.logs;
		return [];
	}
});

const callSelectNode = rpc.declare({
	object: 'luci.sbclient',
	method: 'select_node',
	params: ['tag'],
	expect: {}
});

const callGetFeatures = rpc.declare({
	object: 'luci.sbclient',
	method: 'get_features',
	expect: {}
});

const callToggleFeature = rpc.declare({
	object: 'luci.sbclient',
	method: 'toggle_feature',
	params: ['feature', 'enable'],
	expect: {}
});

const callGetCoreInfo = rpc.declare({
	object: 'luci.sbclient',
	method: 'get_core_info',
	expect: {}
});

const callCheckCoreUpdate = rpc.declare({
	object: 'luci.sbclient',
	method: 'check_core_update',
	expect: {}
});

const callUpgradeCore = rpc.declare({
	object: 'luci.sbclient',
	method: 'upgrade_core',
	params: ['target_tag'],
	expect: {}
});

const callUpgradePanel = rpc.declare({
	object: 'luci.sbclient',
	method: 'upgrade_panel',
	params: ['target_tag'],
	expect: {}
});

const callGetUpgradeStatus = rpc.declare({
	object: 'luci.sbclient',
	method: 'get_upgrade_status',
	expect: {}
});

const callClearCache = rpc.declare({
	object: 'luci.sbclient',
	method: 'clear_cache',
	expect: {}
});

const callTestNat = rpc.declare({
	object: 'luci.sbclient',
	method: 'test_nat',
	params: ['server', 'route_type'],
	expect: {}
});

const callTestDns = rpc.declare({
	object: 'luci.sbclient',
	method: 'test_dns',
	params: ['domain', 'server_type'],
	expect: {}
});

const callGetProfiles = rpc.declare({
	object: 'luci.sbclient',
	method: 'get_profiles',
	expect: { profiles: [] },
	filter: function(res) {
		if (Array.isArray(res)) return res;
		if (res && Array.isArray(res.profiles)) return res.profiles;
		return [];
	}
});

const callGetProfileContent = rpc.declare({
	object: 'luci.sbclient',
	method: 'get_profile_content',
	params: ['profile_sec'],
	expect: {}
});

const callSaveProfileContent = rpc.declare({
	object: 'luci.sbclient',
	method: 'save_profile_content',
	params: ['profile_sec', 'content'],
	expect: {}
});

const callGetConnections = rpc.declare({
	object: 'luci.sbclient',
	method: 'get_connections',
	expect: {}
});

const callCloseConnection = rpc.declare({
	object: 'luci.sbclient',
	method: 'close_connection',
	params: ['id'],
	expect: {}
});

const callSaveProfile = rpc.declare({
	object: 'luci.sbclient',
	method: 'save_profile',
	params: ['name', 'url', 'id', 'update_route', 'auto_update', 'interval'],
	expect: {}
});

const callActivateProfile = rpc.declare({
	object: 'luci.sbclient',
	method: 'activate_profile',
	params: ['profile_sec'],
	expect: {}
});

const callDeleteProfile = rpc.declare({
	object: 'luci.sbclient',
	method: 'delete_profile',
	params: ['name'],
	expect: {}
});

const callSaveCoreSettings = rpc.declare({
	object: 'luci.sbclient',
	method: 'save_core_settings',
	params: ['mode', 'log_level', 'log_enabled', 'ipv6_proxy', 'disable_fakeip'],
	expect: {}
});

const callToggleLog = rpc.declare({
	object: 'luci.sbclient',
	method: 'toggle_log',
	params: ['enabled'],
	expect: {}
});

const callGetEgressInfo = rpc.declare({
	object: 'luci.sbclient',
	method: 'get_egress_info',
	expect: {}
});

const callGetDnsSettings = rpc.declare({
	object: 'luci.sbclient',
	method: 'get_dns_settings',
	expect: {}
});

const callSaveDnsSettings = rpc.declare({
	object: 'luci.sbclient',
	method: 'save_dns_settings',
	params: ['remote_dns', 'direct_dns', 'dns_strategy', 'dns_hijack'],
	expect: {}
});

const callGetProxySettings = rpc.declare({
	object: 'luci.sbclient',
	method: 'get_proxy_settings',
	expect: {}
});

const callSaveProxySettings = rpc.declare({
	object: 'luci.sbclient',
	method: 'save_proxy_settings',
	params: ['mixed_port', 'mixed_lan_access', 'mixed_user', 'mixed_pass'],
	expect: {}
});

const callGetLanDevices = rpc.declare({
	object: 'luci.sbclient',
	method: 'get_lan_devices',
	expect: {}
});

const callSaveDevicePolicy = rpc.declare({
	object: 'luci.sbclient',
	method: 'save_device_policy',
	params: ['mac', 'ip', 'name', 'policy', 'mode', 'node', 'port_mode', 'ports', 'sec'],
	expect: {}
});

const callDeleteDevicePolicy = rpc.declare({
	object: 'luci.sbclient',
	method: 'delete_device_policy',
	params: ['mac', 'ip', 'sec'],
	expect: {}
});

return baseclass.extend({
	getStatus: callStatus,
	callAction: callAction,
	getNodes: callGetNodes,
	updateSub: callUpdateSub,
	updateAllSubs: callUpdateAllSubs,
	testLatency: callTestLatency,
	getLogs: callGetLogs,
	selectNode: callSelectNode,
	getFeatures: callGetFeatures,
	toggleFeature: callToggleFeature,
	saveCoreSettings: callSaveCoreSettings,
	getDnsSettings: callGetDnsSettings,
	saveDnsSettings: callSaveDnsSettings,
	getProxySettings: callGetProxySettings,
	saveProxySettings: callSaveProxySettings,
	getLanDevices: callGetLanDevices,
	saveDevicePolicy: callSaveDevicePolicy,
	deleteDevicePolicy: callDeleteDevicePolicy,
	getEgressInfo: callGetEgressInfo,
	toggleLog: callToggleLog,
	getCoreInfo: callGetCoreInfo,
	checkCoreUpdate: callCheckCoreUpdate,
	upgradeCore: callUpgradeCore,
	upgradePanel: callUpgradePanel,
	getUpgradeStatus: callGetUpgradeStatus,
	clearCache: callClearCache,
	testNat: callTestNat,
	testDns: callTestDns,
	getProfiles: callGetProfiles,
	getProfileContent: callGetProfileContent,
	saveProfileContent: callSaveProfileContent,
	getConnections: callGetConnections,
	closeConnection: callCloseConnection,
	activateProfile: callActivateProfile,
	runSpeedTest: function(route_type, streams, target) {
		const payload = {
			jsonrpc: '2.0',
			id: Date.now(),
			method: 'call',
			params: [
				rpc.getSessionID(),
				'luci.sbclient',
				'run_speed_test',
				{
					route_type: route_type,
					streams: streams,
					target: target
				}
			]
		};
		return request.post(rpc.getBaseURL(), JSON.stringify(payload), {
			timeout: 60000,
			headers: { 'Content-Type': 'application/json' }
		}).then(function(res) {
			const data = res.json();
			if (data && data.error) {
				throw new Error(data.error.message || _('RPC call failed'));
			}
			if (data && Array.isArray(data.result) && data.result[0] === 0) {
				return data.result[1] || {};
			}
			const code = (data && Array.isArray(data.result)) ? data.result[0] : 'unknown';
			if (code === 6) {
				throw new Error(_('Session expired or permission denied. Please refresh the page and log in again.'));
			}
			throw new Error(_('Speed test RPC error (code: ') + code + ')');
		});
	},
	saveProfile: callSaveProfile,
	deleteProfile: callDeleteProfile,

	isValidHostInput: function(raw, allowPort) {
		if (typeof raw !== 'string') return false;
		let v = raw.trim();
		if (!v || v.length > 260) return false;
		v = v.replace(/^[a-zA-Z]+:\/\//, '').replace(/\/.*$/, '').trim();
		if (!v || v.charAt(0) === '-') return false;
		if (/[\s;'"`\\$|&<>(){}]/.test(v)) return false;
		if (allowPort) {
			if (/^\[[0-9a-fA-F:]+\](:[0-9]{1,5})?$/.test(v)) return true;
			if (/^[^:\[\]]+:[0-9]{1,5}$/.test(v)) {
				const parts = v.split(':');
				const p = parseInt(parts[1], 10);
				return p >= 1 && p <= 65535 && /^[A-Za-z0-9][A-Za-z0-9.\-]*$/.test(parts[0]) && parts[0].indexOf('..') < 0;
			}
		}
		if (/^\[?[0-9a-fA-F:]+\]?$/.test(v) && v.indexOf(':') >= 0) return true;
		return /^[A-Za-z0-9][A-Za-z0-9.\-]*$/.test(v) && v.indexOf('..') < 0 && v.charAt(v.length - 1) !== '-';
	},

	renderMobileDock: function(activeSlug) {
		const tabs = [
			{ slug: 'overview', icon: '📊', label: _('Overview') },
			{ slug: 'nodes', icon: '🌐', label: _('Nodes') },
			{ slug: 'profiles', icon: '📁', label: _('Profiles') },
			{ slug: 'acl', icon: '🛡️', label: _('Access') },
			{ slug: 'tools', icon: '🛠️', label: _('Tools') },
			{ slug: 'update', icon: '⚙️', label: _('System') },
			{ slug: 'logs', icon: '📡', label: _('Activity') }
		];
		return E('nav', { class: 'sb-mobile-dock', 'aria-label': _('Sing-box Navigation') }, tabs.map(function(t) {
			const isActive = (t.slug === activeSlug);
			const attrs = {
				class: 'sb-dock-item' + (isActive ? ' sb-dock-active' : ''),
				href: L.url('admin/services/singbox/' + t.slug),
				'aria-label': t.label
			};
			if (isActive) attrs['aria-current'] = 'page';
			return E('a', attrs, [
				E('span', { class: 'sb-dock-icon', 'aria-hidden': 'true' }, t.icon),
				E('span', { class: 'sb-dock-label' }, t.label)
			]);
		}));
	},

	createSubTabs: function(items, defaultId) {
		const list = Array.isArray(items) ? items : [];
		let activeId = defaultId || (list[0] ? list[0].id : '');
		try {
			const h = String(window.location.hash || '');
			const m = h.match(/^#tab=([A-Za-z0-9_-]+)$/);
			if (m && m[1] && list.some(function(it) { return it.id === m[1]; })) {
				activeId = m[1];
			}
		} catch (e) {}

		const navBar = E('div', { class: 'sb-subtabs', role: 'tablist' });
		const bodyWrap = E('div', { class: 'sb-subtabs-body' });
		const btnMap = {};
		const paneMap = {};
		const itemMap = {};

		function setActive(id, skipHash, focusBtn) {
			if (!itemMap[id]) return;
			activeId = id;
			list.forEach(function(it) {
				const isCur = (it.id === id);
				btnMap[it.id].className = 'sb-subtab-btn' + (isCur ? ' is-active' : '');
				btnMap[it.id].setAttribute('aria-selected', isCur ? 'true' : 'false');
				btnMap[it.id].setAttribute('tabindex', isCur ? '0' : '-1');
				paneMap[it.id].style.display = isCur ? 'block' : 'none';
			});
			if (focusBtn && btnMap[id]) btnMap[id].focus();
			if (!skipHash) {
				try {
					if (window.history && window.history.replaceState) {
						window.history.replaceState(null, '', '#tab=' + id);
					}
				} catch (e) {}
			}
			if (typeof itemMap[id].onActivate === 'function') {
				itemMap[id].onActivate();
			}
		}

		list.forEach(function(it, idx) {
			itemMap[it.id] = it;
			const tabId = 'sb-tab-' + it.id;
			const paneId = 'sb-pane-' + it.id;
			const isCur = (it.id === activeId);
			const labelSpan = E('span', { class: 'sb-subtab-text' }, it.label);
			const btn = E('button', {
				type: 'button',
				id: tabId,
				role: 'tab',
				class: 'sb-subtab-btn' + (isCur ? ' is-active' : ''),
				'aria-selected': isCur ? 'true' : 'false',
				'aria-controls': paneId,
				tabindex: isCur ? '0' : '-1',
				click: function() { setActive(it.id, false); },
				keydown: function(ev) {
					let nextIdx = -1;
					if (ev.key === 'ArrowRight') nextIdx = (idx + 1) % list.length;
					else if (ev.key === 'ArrowLeft') nextIdx = (idx - 1 + list.length) % list.length;
					else if (ev.key === 'Home') nextIdx = 0;
					else if (ev.key === 'End') nextIdx = list.length - 1;
					if (nextIdx >= 0) {
						ev.preventDefault();
						setActive(list[nextIdx].id, false, true);
					}
				}
			}, [labelSpan]);
			btnMap[it.id] = btn;
			navBar.appendChild(btn);

			const pane = E('div', {
				id: paneId,
				role: 'tabpanel',
				'aria-labelledby': tabId,
				style: 'display: ' + (isCur ? 'block' : 'none') + ';'
			}, Array.isArray(it.content) ? it.content : [it.content]);
			paneMap[it.id] = pane;
			bodyWrap.appendChild(pane);
		});

		return {
			root: E('div', { class: 'sb-subtabs-container' }, [navBar, bodyWrap]),
			setActive: setActive,
			getActive: function() { return activeId; },
			getButton: function(id) { return btnMap[id]; },
			setLabel: function(id, nextText) {
				if (btnMap[id]) {
					const sp = btnMap[id].querySelector('.sb-subtab-text');
					if (sp) sp.textContent = nextText;
				}
			}
		};
	},

	formatSpeed: function(bytes) {
		if (!bytes || bytes === 0) return '0 B/s';
		const k = 1024;
		const sizes = ['B/s', 'KB/s', 'MB/s', 'GB/s'];
		const i = Math.floor(Math.log(bytes) / Math.log(k));
		return parseFloat((bytes / Math.pow(k, i)).toFixed(2)) + ' ' + sizes[i];
	},

	formatBytes: function(bytes) {
		if (!bytes || bytes === 0) return '0 B';
		const k = 1024;
		const sizes = ['B', 'KB', 'MB', 'GB', 'TB'];
		const i = Math.floor(Math.log(bytes) / Math.log(k));
		return parseFloat((bytes / Math.pow(k, i)).toFixed(2)) + ' ' + sizes[i];
	}
});
