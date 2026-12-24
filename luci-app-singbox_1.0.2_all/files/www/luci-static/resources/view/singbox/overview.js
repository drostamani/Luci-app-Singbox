'use strict';
'require view';
'require ui';
'require poll';
'require singbox.common as sb';

return view.extend({
	load: function() {
		return Promise.all([
			sb.getStatus(),
			sb.getNodes(),
			sb.getFeatures(),
			sb.getProfiles()
		]);
	},

	render: function(data) {
		const status = data[0] || {};
		const nodes = data[1] || [];
		const features = data[2] || { bypass_iran: true, block_ads: true, current_node: 'auto' };
		const profiles = data[3] || [];

		let curFeatures = Object.assign({}, features);
		let currentRunning = status.running === true;

		function executeServiceAction(nextAct) {
			const modalTitle = (nextAct === 'restart') ? _('Restarting...') : _('Applying...');
			const modalMsg = (nextAct === 'restart') ? _('Restarting service...') : _('Please wait...');
			ui.showModal(modalTitle, [E('p', { class: 'spinning' }, modalMsg)]);
			sb.callAction(nextAct).then(function() {
				window.setTimeout(function() {
					refreshDashboard().then(ui.hideModal);
				}, (nextAct === 'restart') ? 1400 : 1200);
			}).catch(function(e) {
				ui.addNotification(null, E('p', {}, e.message || e));
				ui.hideModal();
			});
		}

		// 1. Hero Power Button (Touch-Friendly for Mobile, with Stop confirmation)
		const powerDot = E('span', { class: currentRunning ? 'sb-pulse-dot sb-pulse-green' : 'sb-pulse-dot sb-pulse-red' });
		const powerLabel = E('span', {}, currentRunning ? _('Stop Sing-box (Connected)') : _('Start Sing-box (Tap to Connect)'));

		const powerBtn = E('button', {
			type: 'button',
			class: currentRunning ? 'sb-power-btn sb-power-stop' : 'sb-power-btn sb-power-start',
			click: function() {
				if (currentRunning) {
					ui.showModal(_('Stop Sing-box?'), [
						E('p', {}, _('Stopping Sing-box will disconnect proxy traffic for all LAN devices on this router.')),
						E('div', { class: 'right', style: 'display: flex; justify-content: flex-end; gap: 8px; margin-top: 16px;' }, [
							E('button', { type: 'button', class: 'cbi-button cbi-button-neutral', click: ui.hideModal }, _('Cancel')),
							E('button', { type: 'button', class: 'sb-touch-btn sb-power-stop', click: function() { executeServiceAction('stop'); } }, _('Stop Service'))
						])
					]);
					return;
				}
				executeServiceAction('start');
			}
		}, [
			powerDot,
			powerLabel
		]);

		const restartBtn = E('button', {
			type: 'button',
			class: 'sb-restart-btn',
			click: function() {
				ui.showModal(_('Restart Sing-box?'), [
					E('p', {}, _('Restarting will briefly interrupt active connections for a few seconds.')),
					E('div', { class: 'right', style: 'display: flex; justify-content: flex-end; gap: 8px; margin-top: 16px;' }, [
						E('button', { type: 'button', class: 'cbi-button cbi-button-neutral', click: ui.hideModal }, _('Cancel')),
						E('button', { type: 'button', class: 'sb-touch-btn sb-touch-btn-primary', click: function() { executeServiceAction('restart'); } }, _('Restart Now'))
					])
				]);
			}
		}, [
			E('span', { style: 'margin-inline-end: 6px;' }, '🔄'),
			_('Restart')
		]);

		function resetClearBtn() {
			clearCacheBtn.disabled = false;
			clearCacheBtn.replaceChildren(
				E('span', { style: 'margin-inline-end: 6px;' }, '🧹'),
				document.createTextNode(_('Clear Cache'))
			);
		}

		const clearCacheBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn',
			style: 'min-height: 48px; border-radius: 30px; padding: 10px 18px;',
			click: function() {
				clearCacheBtn.disabled = true;
				clearCacheBtn.textContent = '🧹 ' + _('Cleaning...');
				sb.clearCache().then(function(res) {
					resetClearBtn();
					if (res && res.success) {
						ui.addNotification(null, E('p', {}, '✓ ' + _('DNS, sockets & conntrack cache flushed cleanly.')), 'info');
						refreshDashboard();
					} else {
						ui.addNotification(null, E('p', {}, (res && res.error) ? res.error : _('Failed to clear cache.')));
					}
				}).catch(function(e) {
					resetClearBtn();
					ui.addNotification(null, E('p', {}, e.message || e));
				});
			}
		}, [
			E('span', { style: 'margin-inline-end: 6px;' }, '🧹'),
			_('Clear Cache')
		]);

		function formatNodeLabel(st, ft) {
			const raw = (st && st.active_node) ? st.active_node : ((ft && ft.current_node) ? ft.current_node : 'auto');
			const res = (st && st.resolved_node) ? st.resolved_node : '';
			return (res && res !== raw) ? (raw + ' → ' + res) : raw;
		}

		function formatUptime(secs) {
			const s = Math.max(0, Number(secs) || 0);
			if (s === 0) return '-';
			const h = Math.floor(s / 3600);
			const m = Math.floor((s % 3600) / 60);
			const rem = Math.floor(s % 60);
			if (h > 0) return h + 'h ' + m + 'm';
			if (m > 0) return m + 'm ' + rem + 's';
			return rem + 's';
		}

		function formatMem(kb) {
			const k = Number(kb) || 0;
			if (k <= 0) return '-';
			return (k >= 1024) ? ((k / 1024).toFixed(1) + ' MB') : (k + ' KB');
		}

		function makeSparkline(strokeColor) {
			const ns = 'http://www.w3.org/2000/svg';
			const svg = document.createElementNS(ns, 'svg');
			svg.setAttribute('viewBox', '0 0 120 26');
			svg.setAttribute('preserveAspectRatio', 'none');
			svg.setAttribute('class', 'sb-sparkline');
			svg.setAttribute('aria-hidden', 'true');
			const line = document.createElementNS(ns, 'polyline');
			line.setAttribute('fill', 'none');
			line.setAttribute('stroke', strokeColor);
			line.setAttribute('stroke-width', '2');
			line.setAttribute('stroke-linecap', 'round');
			line.setAttribute('stroke-linejoin', 'round');
			line.setAttribute('points', '0,24 120,24');
			svg.appendChild(line);
			return { svg: svg, line: line, history: [] };
		}

		function pushSparkline(sp, val) {
			sp.history.push(Math.max(0, Number(val) || 0));
			if (sp.history.length > 24) sp.history.shift();
			const maxVal = Math.max.apply(null, sp.history.concat([1024]));
			const n = sp.history.length;
			const pts = sp.history.map(function(v, idx) {
				const x = (n <= 1) ? 120 : Math.round((idx / (n - 1)) * 120);
				const y = 24 - Math.round((v / maxVal) * 20);
				return x + ',' + y;
			});
			sp.line.setAttribute('points', pts.length === 1 ? ('0,' + pts[0].split(',')[1] + ' ' + pts[0]) : pts.join(' '));
		}

		const dlSpark = makeSparkline('var(--sb-accent-ok)');
		const ulSpark = makeSparkline('var(--sb-accent-info)');

		const hasClashApi = (status.clash_api_enabled !== false);
		const statCoreState = E('span', { class: 'sb-stat-value', style: currentRunning ? 'color: var(--sb-accent-ok);' : 'color: var(--sb-accent-danger);' }, currentRunning ? (_('Active') + (status.uptime ? (' · ' + formatUptime(status.uptime)) : '')) : _('Stopped'));
		const statActiveNode = E('span', { class: 'sb-stat-value', style: 'color: var(--sb-link);' }, formatNodeLabel(status, curFeatures));
		const statDlTotal = E('span', { class: 'sb-stat-value', style: 'color: var(--sb-accent-ok);' }, currentRunning ? (hasClashApi ? sb.formatBytes((status.traffic && status.traffic.down) || 0) : _('N/A')) : '-');
		const statDlSpeed = E('span', { class: 'sb-muted', style: 'font-size: 12px; margin-top: 2px; font-weight: 500;' }, currentRunning ? (hasClashApi ? '0 B/s' : _('No Clash API')) : '');
		const statUlTotal = E('span', { class: 'sb-stat-value', style: 'color: var(--sb-accent-info);' }, currentRunning ? (hasClashApi ? sb.formatBytes((status.traffic && status.traffic.up) || 0) : _('N/A')) : '-');
		const statUlSpeed = E('span', { class: 'sb-muted', style: 'font-size: 12px; margin-top: 2px; font-weight: 500;' }, currentRunning ? (hasClashApi ? '0 B/s' : _('No Clash API')) : '');
		const statConns = E('span', { class: 'sb-stat-value' }, currentRunning ? (hasClashApi ? String(status.connections_count || 0) : _('N/A')) : '-');
		const statMemory = E('span', { class: 'sb-stat-value' }, formatMem(status.memory));
		const statNodesCount = E('span', { class: 'sb-stat-value' }, String(nodes.length));

		// 2. Live Telemetry Stats Grid
		const statsGrid = E('div', { class: 'sb-stats-grid' }, [
			E('div', { class: 'sb-stat-pill' }, [
				E('span', { class: 'sb-stat-label' }, _('Core State')),
				statCoreState
			]),
			E('div', { class: 'sb-stat-pill' }, [
				E('span', { class: 'sb-stat-label' }, _('Active Node')),
				statActiveNode
			]),
			E('div', { class: 'sb-stat-pill' }, [
				E('span', { class: 'sb-stat-label' }, _('↓ Download')),
				statDlTotal,
				statDlSpeed,
				dlSpark.svg
			]),
			E('div', { class: 'sb-stat-pill' }, [
				E('span', { class: 'sb-stat-label' }, _('↑ Upload')),
				statUlTotal,
				statUlSpeed,
				ulSpark.svg
			]),
			E('div', { class: 'sb-stat-pill' }, [
				E('span', { class: 'sb-stat-label' }, _('Connections')),
				statConns
			]),
			E('div', { class: 'sb-stat-pill' }, [
				E('span', { class: 'sb-stat-label' }, _('Memory RSS')),
				statMemory
			]),
			E('div', { class: 'sb-stat-pill' }, [
				E('span', { class: 'sb-stat-label' }, _('Nodes Count')),
				statNodesCount
			])
		]);

		let prevDown = (status.traffic && status.traffic.down) || 0;
		let prevUp = (status.traffic && status.traffic.up) || 0;
		let prevTs = Date.now();

		const curModeText = String(status.mode || curFeatures.mode || 'tproxy').toUpperCase();
		const curV6On = (curFeatures.ipv6_proxy === true || status.ipv6_proxy === true);
		const curRealIp = (curFeatures.disable_fakeip !== false && status.disable_fakeip !== false);
		const modeBadgePill = E('span', { class: 'sb-badge-inline', style: 'color: var(--sb-link);' }, '⚡ ' + curModeText);
		const v6BadgePill = E('span', {
			class: 'sb-badge-inline',
			style: curV6On ? 'color: var(--sb-accent-ok); border-color: rgba(16, 185, 129, 0.35);' : ''
		}, curV6On ? ('🌍 ' + _('IPv6 Dual-Stack')) : _('IPv4 Only'));
		const dnsModePill = E('span', {
			class: 'sb-badge-inline',
			style: curRealIp ? 'color: var(--sb-accent-ok); border-color: rgba(16, 185, 129, 0.35);' : 'color: var(--sb-accent-warn); border-color: rgba(245, 158, 11, 0.35);'
		}, curRealIp ? ('🎯 ' + _('Real-IP')) : ('🧪 ' + _('FakeIP')));
		const variantPill = E('span', {
			class: 'sb-badge-inline',
			style: hasClashApi ? 'display: none;' : 'color: var(--sb-accent-warn); border-color: rgba(245, 158, 11, 0.35);'
		}, '🪶 ' + _('Tiny Core'));

		function makeQuickChip(featKey, initialOn, icon, label) {
			let isOn = !!initialOn;
			const chip = E('button', {
				type: 'button',
				'aria-pressed': isOn ? 'true' : 'false',
				class: 'sb-chip-toggle' + (isOn ? ' sb-active' : ''),
				click: function() {
					const nextVal = !isOn;
					ui.showModal(_('Applying Setting...'), [E('p', { class: 'spinning' }, _('Updating routing rule & reloading Sing-box...'))]);
					sb.toggleFeature(featKey, nextVal).then(function(res) {
						ui.hideModal();
						if (res && res.success) {
							isOn = nextVal;
							chip.className = 'sb-chip-toggle' + (isOn ? ' sb-active' : '');
							chip.setAttribute('aria-pressed', isOn ? 'true' : 'false');
							ui.addNotification(null, E('p', {}, '✓ ' + label + ': ' + (isOn ? _('Enabled') : _('Disabled'))), 'info');
							refreshDashboard();
						} else {
							ui.addNotification(null, E('p', {}, (res && res.error) ? res.error : _('Failed to toggle option')));
						}
					}).catch(function(e) {
						ui.hideModal();
						ui.addNotification(null, E('p', {}, e.message || e));
					});
				}
			}, [
				E('span', {}, icon),
				E('span', {}, label)
			]);
			chip.syncState = function(nextOn) {
				isOn = !!nextOn;
				chip.className = 'sb-chip-toggle' + (isOn ? ' sb-active' : '');
				chip.setAttribute('aria-pressed', isOn ? 'true' : 'false');
			};
			return chip;
		}

		const chipBypassIran = makeQuickChip('bypass_iran', features.bypass_iran !== false, '🇮🇷', _('Bypass Iran'));
		const chipBlockAds = makeQuickChip('block_ads', features.block_ads !== false, '🛡️', _('Block Ads'));
		const chipIpv6 = makeQuickChip('ipv6_proxy', features.ipv6_proxy === true, '🌍', _('IPv6 Proxy'));
		const chipRealIp = makeQuickChip('disable_fakeip', features.disable_fakeip !== false, '🎯', _('Real-IP DNS'));

		// Hero Card Assembly
		const heroCard = E('div', { class: 'sb-hero-card ' + (currentRunning ? 'sb-hero-running' : 'sb-hero-stopped') }, [
			E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 12px;' }, [
				E('div', {}, [
					E('div', { style: 'display: flex; align-items: center; flex-wrap: wrap; gap: 8px;' }, [
						E('h3', { style: 'margin: 0; font-size: 18px; font-weight: 700;' }, _('Sing-box Router Proxy')),
						modeBadgePill,
						v6BadgePill,
						dnsModePill,
						variantPill
					]),
					E('p', { class: 'sb-muted', style: 'margin: 4px 0 0 0; font-size: 13px;' }, _('Transparent proxy & smart routing for OpenWrt 25.12+'))
				]),
				E('div', { class: 'sb-hero-buttons', style: 'display: flex; flex-wrap: wrap; gap: 8px; align-items: center;' }, [
					powerBtn,
					restartBtn,
					clearCacheBtn
				])
			]),
			statsGrid,
			E('div', { class: 'sb-toggles-container' }, [
				chipBypassIran,
				chipBlockAds,
				chipIpv6,
				chipRealIp
			])
		]);

		function applyRunningVisual(running) {
			currentRunning = running;
			heroCard.className = 'sb-hero-card ' + (running ? 'sb-hero-running' : 'sb-hero-stopped');
			powerBtn.className = running ? 'sb-power-btn sb-power-stop' : 'sb-power-btn sb-power-start';
			powerDot.className = running ? 'sb-pulse-dot sb-pulse-green' : 'sb-pulse-dot sb-pulse-red';
			powerLabel.textContent = running ? _('Stop Sing-box (Connected)') : _('Start Sing-box (Tap to Connect)');
			statCoreState.style.color = running ? '#10b981' : '#ef4444';
		}

		poll.add(function() {
			if (typeof document !== 'undefined' && document.visibilityState === 'hidden') {
				return Promise.resolve();
			}
			return sb.getStatus().then(function(st) {
				if (!st) return;
				const now = Date.now();
				const dt = Math.max(0.5, (now - prevTs) / 1000.0);
				const running = st.running === true;
				const curDown = (st.traffic && st.traffic.down) || 0;
				const curUp = (st.traffic && st.traffic.up) || 0;
				const dDown = (curDown >= prevDown) ? (curDown - prevDown) : curDown;
				const dUp = (curUp >= prevUp) ? (curUp - prevUp) : curUp;
				prevDown = curDown;
				prevUp = curUp;
				prevTs = now;

				applyRunningVisual(running);
				statCoreState.textContent = running ? (_('Active') + (st.uptime ? (' · ' + formatUptime(st.uptime)) : '')) : _('Stopped');
				if (st.active_node) {
					const disp = formatNodeLabel(st, curFeatures);
					statActiveNode.textContent = disp;
					const badge = document.getElementById('sb-active-node-badge');
					if (badge) badge.textContent = disp;
				}
				if (st.mode) {
					modeBadgePill.textContent = '⚡ ' + String(st.mode).toUpperCase();
				}
				if (typeof st.ipv6_proxy === 'boolean') {
					v6BadgePill.textContent = st.ipv6_proxy ? ('🌍 ' + _('IPv6 Dual-Stack')) : _('IPv4 Only');
					v6BadgePill.style.color = st.ipv6_proxy ? 'var(--sb-accent-ok)' : '';
					v6BadgePill.style.borderColor = st.ipv6_proxy ? 'rgba(16, 185, 129, 0.35)' : '';
					chipIpv6.syncState(st.ipv6_proxy);
				}
				if (typeof st.disable_fakeip === 'boolean') {
					dnsModePill.textContent = st.disable_fakeip ? ('🎯 ' + _('Real-IP')) : ('🧪 ' + _('FakeIP'));
					dnsModePill.style.color = st.disable_fakeip ? 'var(--sb-accent-ok)' : 'var(--sb-accent-warn)';
					dnsModePill.style.borderColor = st.disable_fakeip ? 'rgba(16, 185, 129, 0.35)' : 'rgba(245, 158, 11, 0.35)';
					chipRealIp.syncState(st.disable_fakeip);
				}
				const clashOk = (st.clash_api_enabled !== false);
				variantPill.style.display = clashOk ? 'none' : '';
				const dlRate = (running && clashOk) ? (dDown / dt) : 0;
				const ulRate = (running && clashOk) ? (dUp / dt) : 0;
				if (!running) {
					statDlTotal.textContent = '-';
					statDlSpeed.textContent = '';
					statUlTotal.textContent = '-';
					statUlSpeed.textContent = '';
					statConns.textContent = '-';
				} else if (!clashOk) {
					statDlTotal.textContent = _('N/A');
					statDlSpeed.textContent = _('No Clash API');
					statUlTotal.textContent = _('N/A');
					statUlSpeed.textContent = _('No Clash API');
					statConns.textContent = _('N/A');
				} else if (st.stats_source === 'none') {
					statDlTotal.textContent = sb.formatBytes(curDown);
					statDlSpeed.textContent = _('Waiting API...');
					statUlTotal.textContent = sb.formatBytes(curUp);
					statUlSpeed.textContent = _('Waiting API...');
					statConns.textContent = String(st.connections_count || 0);
				} else {
					statDlTotal.textContent = sb.formatBytes(curDown);
					statDlSpeed.textContent = sb.formatSpeed(dlRate);
					statUlTotal.textContent = sb.formatBytes(curUp);
					statUlSpeed.textContent = sb.formatSpeed(ulRate);
					pushSparkline(dlSpark, dlRate);
					pushSparkline(ulSpark, ulRate);
					statConns.textContent = String(st.connections_count || 0);
				}
				statMemory.textContent = formatMem(st.memory);
			}).catch(function() {});
		}, 5);

		if (typeof document !== 'undefined' && document.addEventListener) {
			document.addEventListener('visibilitychange', function() {
				if (document.visibilityState === 'visible') {
					refreshDashboard();
				}
			});
		}

		// 4. Switch Node Action Logic
		let isSwitching = false;
		let prevNodeValue = 'auto';
		let prevProfileValue = '';
		const switchStatusSpan = E('span', {
			id: 'sb-switch-status',
			'aria-live': 'polite',
			style: 'font-size: 14px; font-weight: 600; color: var(--sb-accent-ok); display: inline-flex; align-items: center; gap: 6px;'
		});

		function doSwitch(selectedTag) {
			if (!selectedTag || isSwitching) return;
			isSwitching = true;
			switchStatusSpan.style.color = '#3b82f6';
			switchStatusSpan.replaceChildren(
				E('span', { class: 'spinning' }),
				document.createTextNode(' ' + _('Switching to: ') + selectedTag + '...')
			);

			sb.selectNode(selectedTag).then(function(res) {
				isSwitching = false;
				if (!res || res.success === false) {
					nodeSelect.value = prevNodeValue;
					const errMsg = (res && res.error) ? res.error : _('Failed to switch node.');
					switchStatusSpan.style.color = '#ef4444';
					switchStatusSpan.textContent = '✗ ' + errMsg;
					ui.addNotification(null, E('p', {}, errMsg));
					return;
				}
				prevNodeValue = selectedTag;
				const activeTag = (res && res.current_node) ? res.current_node : selectedTag;
				const nodeBadge = document.getElementById('sb-active-node-badge');
				if (nodeBadge) {
					nodeBadge.textContent = activeTag;
				}
				if (statActiveNode) {
					statActiveNode.textContent = activeTag;
				}
				switchStatusSpan.style.color = '#10b981';
				switchStatusSpan.replaceChildren(
					document.createTextNode('✓ ' + _('Active: ')),
					E('strong', {}, activeTag)
				);
				ui.addNotification(null, E('p', {}, '✓ ' + _('Active node changed to: ') + activeTag), 'info');
				refreshDashboard();
			}).catch(function(e) {
				isSwitching = false;
				nodeSelect.value = prevNodeValue;
				switchStatusSpan.style.color = '#ef4444';
				switchStatusSpan.textContent = '✗ ' + (e.message || e);
				ui.addNotification(null, E('p', {}, e.message || e));
			});
		}

		// Active Profile Selector (Right beside Active Outbound Node Selector)
		const profileSelect = E('select', {
			id: 'sb-profile-select',
			class: 'cbi-input-select sb-large-input',
			style: 'min-width: 210px; font-size: 14px; padding: 10px 14px; border-radius: 8px;',
			change: function(ev) {
				const chosenId = ev.target.value;
				if (!chosenId) return;
				ui.showModal(_('Switching Profile...'), [E('p', { class: 'spinning' }, _('Activating selected profile, resetting DNS & restarting tunnel...'))]);
				sb.activateProfile(chosenId).then(function(res) {
					if (res && res.success) {
						prevProfileValue = chosenId;
						ui.addNotification(null, E('p', {}, '✓ ' + _('Profile switched to: ') + (res.name || chosenId) + ' (' + (res.count || 0) + ' ' + _('nodes') + ')'), 'info');
						refreshDashboard().then(ui.hideModal);
					} else {
						profileSelect.value = prevProfileValue;
						ui.hideModal();
						ui.addNotification(null, E('p', {}, (res && res.error) ? res.error : _('Failed to switch profile.')));
					}
				}).catch(function(err) {
					profileSelect.value = prevProfileValue;
					ui.hideModal();
					ui.addNotification(null, E('p', {}, err.message || err));
				});
			}
		});

		// Active Outbound Node Selector (Instant Switch on Select)
		const nodeSelect = E('select', {
			id: 'sb-node-select',
			class: 'cbi-input-select sb-large-input',
			style: 'min-width: 240px; font-size: 14px; padding: 10px 14px; border-radius: 8px;',
			change: function(ev) {
				doSwitch(ev.target.value);
			}
		});

		const activeNodeBadge = E('strong', {
			id: 'sb-active-node-badge',
			style: 'color: #3b82f6; font-size: 15px;'
		}, features.current_node || 'auto');

		function renderSelectors(curProfiles, curNodes, curFeat, curSt) {
			profileSelect.innerHTML = '';
			if (!curProfiles || curProfiles.length === 0) {
				profileSelect.appendChild(E('option', { value: '', disabled: true, selected: true }, '-- ' + _('No Profiles Added') + ' --'));
			} else {
				curProfiles.forEach(function(p) {
					if (!p || !p.id) return;
					const label = '📁 ' + (p.name || p.id) + ' (' + (p.node_count || 0) + ')';
					const opt = E('option', { value: p.id }, label);
					if (p.active) opt.selected = true;
					profileSelect.appendChild(opt);
				});
			}
			prevProfileValue = profileSelect.value || '';

			const rawCurNode = (curFeat && curFeat.current_node) ? curFeat.current_node : 'auto';
			const nodeList = curNodes || [];
			const nodeExists = nodeList.some(function(n) { return n && n.tag === rawCurNode; });
			const curNode = (rawCurNode === 'auto' || rawCurNode === 'direct' || nodeExists)
				? rawCurNode
				: ((curSt && curSt.active_node) ? curSt.active_node : 'auto');
			const isAutoSelected = (curNode === 'auto' || curNode.toLowerCase().indexOf('auto') >= 0);

			nodeSelect.innerHTML = '';
			nodeSelect.appendChild(E('option', { value: 'auto', selected: isAutoSelected }, '⚡ ' + _('Auto (URL Test Best Latency)')));
			nodeSelect.appendChild(E('option', { value: 'direct', selected: (curNode === 'direct') }, '➡️ ' + _('Direct (Bypass Proxy)')));
			nodeList.forEach(function(n) {
				if (n && n.tag) {
					const opt = E('option', { value: n.tag }, n.tag + ' (' + (n.type || '').toUpperCase() + ')');
					if (n.tag === curNode) opt.selected = true;
					nodeSelect.appendChild(opt);
				}
			});
			prevNodeValue = nodeSelect.value || 'auto';
		}

		function refreshDashboard() {
			return Promise.all([
				sb.getStatus(),
				sb.getNodes(),
				sb.getFeatures(),
				sb.getProfiles()
			]).then(function(fresh) {
				const st = fresh[0] || {};
				const nd = fresh[1] || [];
				const ft = fresh[2] || {};
				const pr = fresh[3] || [];
				curFeatures = Object.assign({}, ft);
				const running = st.running === true;
				applyRunningVisual(running);
				statCoreState.textContent = running ? (_('Active') + (st.uptime ? (' · ' + formatUptime(st.uptime)) : '')) : _('Stopped');
				const shownNode = formatNodeLabel(st, ft);
				statActiveNode.textContent = shownNode;
				activeNodeBadge.textContent = shownNode;
				modeBadgePill.textContent = '⚡ ' + String(st.mode || ft.mode || 'tproxy').toUpperCase();
				const v6Next = (ft.ipv6_proxy === true || st.ipv6_proxy === true);
				v6BadgePill.textContent = v6Next ? ('🌍 ' + _('IPv6 Dual-Stack')) : _('IPv4 Only');
				v6BadgePill.style.color = v6Next ? 'var(--sb-accent-ok)' : '';
				v6BadgePill.style.borderColor = v6Next ? 'rgba(16, 185, 129, 0.35)' : '';
				const realIpNext = (ft.disable_fakeip !== false && st.disable_fakeip !== false);
				dnsModePill.textContent = realIpNext ? ('🎯 ' + _('Real-IP')) : ('🧪 ' + _('FakeIP'));
				dnsModePill.style.color = realIpNext ? 'var(--sb-accent-ok)' : 'var(--sb-accent-warn)';
				dnsModePill.style.borderColor = realIpNext ? 'rgba(16, 185, 129, 0.35)' : 'rgba(245, 158, 11, 0.35)';
				chipBypassIran.syncState(ft.bypass_iran !== false);
				chipBlockAds.syncState(ft.block_ads !== false);
				chipIpv6.syncState(ft.ipv6_proxy === true);
				chipRealIp.syncState(realIpNext);
				statConns.textContent = running ? String(st.connections_count || 0) : '-';
				statMemory.textContent = formatMem(st.memory);
				statNodesCount.textContent = String(nd.length);
				if (!running) {
					statDlTotal.textContent = '-';
					statDlSpeed.textContent = '';
					statUlTotal.textContent = '-';
					statUlSpeed.textContent = '';
				}
				renderSelectors(pr, nd, ft, st);
			}).catch(function() {});
		}

		renderSelectors(profiles, nodes, features, status);

		const activeNodeCard = E('div', {
			style: 'display: inline-flex; align-items: center; gap: 8px; padding: 6px 14px; border-radius: 20px; background: rgba(59, 130, 246, 0.12); border: 1px solid rgba(59, 130, 246, 0.35);'
		}, [
			E('span', { class: 'sb-pulse-dot sb-pulse-green' }),
			E('span', { class: 'sb-muted', style: 'font-size: 13px;' }, _('Active: ')),
			activeNodeBadge
		]);

		// Mobile Floating Dock
		const mobileDock = sb.renderMobileDock('overview');

		return E('div', { class: 'cbi-map' }, [
			heroCard,

			// Active Profile & Outbound Node selector card
			E('div', { class: 'cbi-section sb-hero-card' }, [
				E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 10px; margin-bottom: 6px;' }, [
					E('h3', { style: 'margin: 0;' }, '🌐 ' + _('Active Profile & Outbound Node')),
					activeNodeCard
				]),
				E('p', { class: 'cbi-section-descr', style: 'margin: 0 0 14px 0;' }, _('Switch subscription profile or select a proxy node immediately.')),
				E('div', { style: 'display: flex; flex-wrap: wrap; gap: 14px; align-items: flex-end;' }, [
					E('div', { style: 'display: flex; flex-direction: column; gap: 6px; flex: 1; min-width: 210px;' }, [
						E('div', { style: 'display: flex; justify-content: space-between; align-items: center;' }, [
							E('label', { for: 'sb-profile-select', class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, '📁 ' + _('Active Profile')),
							E('a', { href: L.url('admin/services/singbox/profiles'), class: 'sb-link', style: 'font-size: 12px; text-decoration: none;' }, '➕ ' + _('Manage'))
						]),
						profileSelect
					]),
					E('div', { style: 'display: flex; flex-direction: column; gap: 6px; flex: 1.2; min-width: 240px;' }, [
						E('label', { for: 'sb-node-select', class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, '🚀 ' + _('Outbound Node')),
						nodeSelect
					])
				]),
				E('div', { style: 'margin-top: 10px; min-height: 22px;' }, [switchStatusSpan])
			]),

			mobileDock
		]);
	}
});
