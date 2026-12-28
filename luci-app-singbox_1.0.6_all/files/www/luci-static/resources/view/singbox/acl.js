'use strict';
'require view';
'require ui';
'require singbox.common as sb';

return view.extend({
	load: function() {
		return sb.getLanDevices();
	},

	render: function(data) {
		const initialDevices = data || {};
		const totalVal = E('span', { class: 'sb-stat-value', style: 'color: var(--sb-link);' }, '-');
		const onlineVal = E('span', { class: 'sb-stat-value', style: 'color: var(--sb-accent-ok);' }, '-');
		const rulesVal = E('span', { class: 'sb-stat-value', style: 'color: var(--sb-accent-info);' }, '-');
		const activeNodeVal = E('span', { class: 'sb-stat-value' }, initialDevices.active_node || 'proxy');

		const tableBody = E('tbody', {});
		const statusText = E('div', { class: 'sb-muted', 'aria-live': 'polite', style: 'font-size: 12px;' }, _('Loading OpenWrt LAN devices...'));
		const fakeipHintBox = E('div', { style: 'margin-top: 10px;' });

		const filterInput = E('input', {
			type: 'text',
			class: 'cbi-input-text sb-large-input',
			'aria-label': _('Filter devices'),
			placeholder: _('🔍 Filter by name, IP, MAC, node, or mode...'),
			style: 'max-width: 320px; min-height: 38px; font-size: 13px;',
			input: function() { applyFilter(); }
		});

		function applyFilter() {
			const q = filterInput.value.toLowerCase().trim();
			tableBody.querySelectorAll('tr').forEach(function(tr) {
				const txt = (tr.dataset.search || tr.textContent || '').toLowerCase();
				tr.style.display = (!q || txt.indexOf(q) >= 0) ? '' : 'none';
			});
		}

		function buildModeSelect(curMode) {
			const sel = E('select', {
				class: 'cbi-input-select sb-large-input',
				style: 'min-width: 170px; min-height: 38px; font-size: 13px;'
			}, [
				E('option', { value: 'default' }, '🌐 ' + _('Default (Router Rules)')),
				E('option', { value: 'smart' }, '🛡️ ' + _('Smart Route (Bypass Iran)')),
				E('option', { value: 'global' }, '🚀 ' + _('All Proxy (Global)')),
				E('option', { value: 'direct' }, '🇮🇷 ' + _('Direct (No Proxy)')),
				E('option', { value: 'block' }, '🚫 ' + _('Block Internet'))
			]);
			sel.value = curMode || 'default';
			return sel;
		}

		function buildNodeSelect(curNode, nodeTags) {
			const sel = E('select', {
				class: 'cbi-input-select sb-large-input',
				style: 'min-width: 165px; min-height: 38px; font-size: 13px;'
			}, [
				E('option', { value: '' }, '⭐ ' + _('Active Router Node'))
			]);
			const tags = Array.isArray(nodeTags) ? nodeTags : [];
			let found = !curNode;
			if (tags.length > 0) {
				const grp = E('optgroup', { label: _('Specific Proxy Node') }, []);
				tags.forEach(function(t) {
					if (t === curNode) found = true;
					grp.appendChild(E('option', { value: t }, '📡 ' + t));
				});
				sel.appendChild(grp);
			}
			if (curNode && !found) {
				sel.appendChild(E('option', { value: curNode }, '📡 ' + curNode + ' (' + _('Missing') + ')'));
			}
			sel.value = curNode || '';
			return sel;
		}

		function buildPortModeSelect(curPortMode) {
			const sel = E('select', {
				class: 'cbi-input-select sb-large-input',
				style: 'min-width: 165px; min-height: 38px; font-size: 13px;'
			}, [
				E('option', { value: 'all' }, _('All Ports (TCP + UDP)')),
				E('option', { value: 'tcp_only' }, _('TCP Only (UDP Direct)')),
				E('option', { value: 'udp_only' }, _('UDP Only (TCP Direct)')),
				E('option', { value: 'web_only' }, _('Web Only (80, 443)')),
				E('option', { value: 'only_ports' }, _('Only Custom Ports')),
				E('option', { value: 'bypass_ports' }, _('Bypass Custom Ports'))
			]);
			sel.value = curPortMode || 'all';
			return sel;
		}

		function syncControlStates(modeSel, nodeSel, portModeSel, portsInput) {
			const m = modeSel.value;
			const pm = portModeSel.value;
			const usesProxyNode = (m === 'smart' || m === 'global');
			nodeSel.disabled = !usesProxyNode;
			nodeSel.style.opacity = usesProxyNode ? '1' : '0.5';

			const isDefault = (m === 'default');
			portModeSel.disabled = isDefault;
			portModeSel.style.opacity = isDefault ? '0.5' : '1';

			const needsCustomPorts = !isDefault && (pm === 'only_ports' || pm === 'bypass_ports');
			portsInput.style.display = needsCustomPorts ? 'block' : 'none';
			portsInput.disabled = !needsCustomPorts;
		}

		function syncFakeipHint(res) {
			fakeipHintBox.innerHTML = '';
			if (res && res.disable_fakeip === false) {
				fakeipHintBox.appendChild(E('div', {
					class: 'sb-stat-pill',
					style: 'border-inline-start: 4px solid var(--sb-accent-warn); font-size: 12px;'
				}, 'ℹ️ ' + _('Fake-IP DNS is active: "Direct (No Proxy)" devices automatically receive Real IP DNS; partial port filters ("TCP Only" / "Web Only") work best when Real-IP DNS is enabled in System Settings.')));
			}
		}

		function renderDevicesData(res) {
			tableBody.innerHTML = '';
			const list = (res && Array.isArray(res.devices)) ? res.devices : [];
			const nodeTags = (res && Array.isArray(res.node_tags)) ? res.node_tags : [];
			let onlineCnt = 0;
			let customCnt = 0;
			list.forEach(function(d) {
				if (d.online) onlineCnt++;
				if (d.mode && d.mode !== 'default') customCnt++;
			});
			totalVal.textContent = String(list.length);
			onlineVal.textContent = String(onlineCnt);
			rulesVal.textContent = String(customCnt);
			activeNodeVal.textContent = (res && res.active_node) ? res.active_node : 'proxy';
			syncFakeipHint(res);

			if (list.length === 0) {
				statusText.textContent = _('No connected devices found yet. You can also add a manual IP, CIDR subnet, or MAC rule above.');
				return;
			}
			statusText.textContent = _('Detected ') + list.length + _(' device(s)/rule(s). Active rules follow DHCP IP updates automatically via MAC.');

			list.forEach(function(d) {
				const curMode = d.mode || 'default';
				const curNode = d.node || '';
				const curPortMode = d.port_mode || 'all';
				const curPorts = d.ports || '';

				const modeSel = buildModeSelect(curMode);
				const nodeSel = buildNodeSelect(curNode, nodeTags);
				const portModeSel = buildPortModeSelect(curPortMode);
				const portsInput = E('input', {
					type: 'text',
					class: 'cbi-input-text sb-large-input',
					placeholder: _('e.g. 80,443,8000-8100'),
					value: curPorts,
					style: 'min-width: 165px; min-height: 34px; font-size: 12px; font-family: monospace; margin-top: 6px; display: none;'
				});

				modeSel.addEventListener('change', function() { syncControlStates(modeSel, nodeSel, portModeSel, portsInput); });
				portModeSel.addEventListener('change', function() { syncControlStates(modeSel, nodeSel, portModeSel, portsInput); });
				syncControlStates(modeSel, nodeSel, portModeSel, portsInput);

				const applyBtn = E('button', {
					type: 'button',
					class: 'sb-touch-btn sb-touch-btn-primary',
					style: 'min-height: 36px; padding: 4px 12px; font-size: 13px;',
					click: function() {
						const nextMode = modeSel.value;
						const nextNode = (nextMode === 'smart' || nextMode === 'global') ? nodeSel.value : '';
						const nextPortMode = (nextMode === 'default') ? 'all' : portModeSel.value;
						const nextPorts = (nextPortMode === 'only_ports' || nextPortMode === 'bypass_ports') ? portsInput.value.trim() : '';

						applyBtn.disabled = true;
						applyBtn.textContent = _('Applying...');
						sb.saveDevicePolicy(d.mac || '', d.ip || '', d.name || '', '', nextMode, nextNode, nextPortMode, nextPorts, d.sec || '').then(function(r) {
							applyBtn.disabled = false;
							applyBtn.textContent = _('Apply');
							if (r && r.success) {
								ui.addNotification(null, E('p', {}, '✓ ' + (d.name || d.ip || d.mac) + ' → ' + nextMode + (nextNode ? (' (' + nextNode + ')') : '')), 'info');
								loadDevices();
							} else {
								ui.addNotification(null, E('p', {}, (r && r.error) ? r.error : _('Failed to save Access Control rule.')));
							}
						}).catch(function(err) {
							applyBtn.disabled = false;
							applyBtn.textContent = _('Apply');
							ui.addNotification(null, E('p', {}, err.message || err));
						});
					}
				}, _('Apply'));

				const rowActions = [applyBtn];
				if (curMode !== 'default' || d.manual) {
					const resetBtn = E('button', {
						type: 'button',
						class: 'sb-touch-btn sb-power-stop',
						style: 'min-height: 36px; padding: 4px 10px; font-size: 12px;',
						title: d.manual ? _('Delete rule') : _('Reset to Default'),
						click: function() {
							resetBtn.disabled = true;
							sb.deleteDevicePolicy(d.mac || '', d.ip || '', d.sec || '').then(function(r) {
								resetBtn.disabled = false;
								if (r && r.success) {
									ui.addNotification(null, E('p', {}, '✓ ' + (d.name || d.ip || d.mac) + ': ' + _('Reset to Default')), 'info');
									loadDevices();
								} else {
									ui.addNotification(null, E('p', {}, (r && r.error) ? r.error : _('Failed to reset rule.')));
								}
							}).catch(function(err) {
								resetBtn.disabled = false;
								ui.addNotification(null, E('p', {}, err.message || err));
							});
						}
					}, d.manual ? '🗑️' : '↺');
					rowActions.push(resetBtn);
				}

				const badgeStyle = d.manual
					? 'background: rgba(59, 130, 246, 0.16); color: #60a5fa;'
					: (d.online ? 'background: rgba(16, 185, 129, 0.15); color: #10b981;' : 'background: rgba(107, 114, 128, 0.18); color: #9ca3af;');
				const badgeLabel = d.manual ? _('Manual Rule') : (d.online ? _('Online') : _('Offline'));

				const badge = E('span', {
					style: 'display: inline-block; font-size: 11px; font-weight: 600; padding: 2px 7px; border-radius: 9999px; margin-inline-start: 6px; ' + badgeStyle
				}, badgeLabel);

				const ipText = (Array.isArray(d.ips) && d.ips.length > 0) ? d.ips.join(', ') : (d.ip || '-');
				const trafficTotal = (d.download || 0) + (d.upload || 0);

				let rowAccent = '';
				if (curMode === 'block') rowAccent = 'border-inline-start: 3px solid var(--sb-accent-danger);';
				else if (curMode === 'direct') rowAccent = 'border-inline-start: 3px solid var(--sb-accent-ok);';
				else if (curMode === 'global' || curMode === 'smart') rowAccent = 'border-inline-start: 3px solid var(--sb-accent-info);';

				tableBody.appendChild(E('tr', {
					style: rowAccent,
					'data-search': [d.name || '', ipText, d.mac || '', curMode, curNode, curPortMode, curPorts].join(' ')
				}, [
					E('td', {}, [
						E('div', { style: 'font-weight: 600;' }, [
							document.createTextNode(d.name || (d.manual ? _('Manual Target') : _('Unnamed Device'))),
							badge
						]),
						E('div', { class: 'sb-muted', style: 'font-size: 11px; font-family: monospace; direction: ltr;' }, (d.mac || 'no-mac') + (d.iface ? (' · ' + d.iface) : ''))
					]),
					E('td', { style: 'font-family: monospace; font-size: 12px; direction: ltr; word-break: break-all;' }, [
						E('div', {}, ipText),
						E('div', { class: 'sb-muted', style: 'font-size: 11px; margin-top: 2px;' },
							String(d.connections || 0) + ' ' + _('flows') + (trafficTotal > 0 ? (' · ↓' + sb.formatBytes(d.download || 0) + ' ↑' + sb.formatBytes(d.upload || 0)) : ''))
					]),
					E('td', {}, modeSel),
					E('td', {}, nodeSel),
					E('td', {}, [portModeSel, portsInput]),
					E('td', { style: 'text-align: end;' }, [
						E('div', { style: 'display: flex; justify-content: flex-end; gap: 6px;' }, rowActions)
					])
				]));
			});
			applyFilter();
		}

		let cachedNodeTags = Array.isArray(initialDevices.node_tags) ? initialDevices.node_tags : [];

		// Manual Add Rule Card
		const manNameInput = E('input', {
			type: 'text',
			class: 'cbi-input-text sb-large-input',
			placeholder: _('e.g. PS5 or Office VLAN'),
			style: 'width: 100%; box-sizing: border-box; font-size: 13px;'
		});
		const manTargetInput = E('input', {
			type: 'text',
			class: 'cbi-input-text sb-large-input',
			placeholder: _('IP / CIDR / MAC (e.g. 192.168.1.50 or 192.168.1.0/24)'),
			style: 'width: 100%; box-sizing: border-box; font-family: monospace; font-size: 13px;'
		});
		const manModeSel = buildModeSelect('smart');
		const manNodeSel = buildNodeSelect('', cachedNodeTags);
		const manPortModeSel = buildPortModeSelect('all');
		const manPortsInput = E('input', {
			type: 'text',
			class: 'cbi-input-text sb-large-input',
			placeholder: _('e.g. 80,443,3478,50000-65535'),
			style: 'width: 100%; box-sizing: border-box; font-family: monospace; font-size: 13px; display: none;'
		});
		manModeSel.style.width = '100%';
		manNodeSel.style.width = '100%';
		manPortModeSel.style.width = '100%';

		manModeSel.addEventListener('change', function() { syncControlStates(manModeSel, manNodeSel, manPortModeSel, manPortsInput); });
		manPortModeSel.addEventListener('change', function() { syncControlStates(manModeSel, manNodeSel, manPortModeSel, manPortsInput); });
		syncControlStates(manModeSel, manNodeSel, manPortModeSel, manPortsInput);

		const addRuleBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn sb-touch-btn-primary',
			style: 'min-height: 40px; font-size: 13px;',
			click: function() {
				const tgt = manTargetInput.value.trim();
				const label = manNameInput.value.trim();
				const m = manModeSel.value;
				const n = (m === 'smart' || m === 'global') ? manNodeSel.value : '';
				const pm = (m === 'default') ? 'all' : manPortModeSel.value;
				const ps = (pm === 'only_ports' || pm === 'bypass_ports') ? manPortsInput.value.trim() : '';

				if (!tgt) {
					ui.addNotification(null, E('p', {}, _('Please enter a target IP, CIDR subnet, or MAC address.')));
					return;
				}
				if (m === 'default') {
					ui.addNotification(null, E('p', {}, _('Choose Smart Route, All Proxy, Direct, or Block for a manual rule.')));
					return;
				}
				const isMac = /^[0-9a-fA-F]{2}(:[0-9a-fA-F]{2}){5}$/.test(tgt);
				addRuleBtn.disabled = true;
				addRuleBtn.textContent = _('Adding...');
				sb.saveDevicePolicy(isMac ? tgt.toLowerCase() : '', isMac ? '' : tgt, label, '', m, n, pm, ps, '').then(function(r) {
					addRuleBtn.disabled = false;
					addRuleBtn.textContent = '➕ ' + _('Add Access Rule');
					if (r && r.success) {
						manNameInput.value = '';
						manTargetInput.value = '';
						manPortsInput.value = '';
						ui.addNotification(null, E('p', {}, '✓ ' + _('Manual Access Control rule added: ') + tgt), 'info');
						loadDevices();
					} else {
						ui.addNotification(null, E('p', {}, (r && r.error) ? r.error : _('Failed to add rule.')));
					}
				}).catch(function(err) {
					addRuleBtn.disabled = false;
					addRuleBtn.textContent = '➕ ' + _('Add Access Rule');
					ui.addNotification(null, E('p', {}, err.message || err));
				});
			}
		}, '➕ ' + _('Add Access Rule'));

		const refreshBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn sb-touch-btn-primary',
			style: 'min-height: 38px; font-size: 13px;',
			click: function() { loadDevices(); }
		}, '🔄 ' + _('Refresh Devices'));

		function rebuildManualNodes(tags) {
			const prev = manNodeSel.value;
			const fresh = buildNodeSelect(prev, tags);
			fresh.style.width = '100%';
			manNodeSel.replaceChildren.apply(manNodeSel, Array.prototype.slice.call(fresh.childNodes));
			manNodeSel.value = prev || '';
		}

		function loadDevices() {
			refreshBtn.disabled = true;
			return sb.getLanDevices().then(function(res) {
				refreshBtn.disabled = false;
				if (res && Array.isArray(res.node_tags)) {
					cachedNodeTags = res.node_tags;
					rebuildManualNodes(cachedNodeTags);
				}
				renderDevicesData(res);
			}).catch(function(err) {
				refreshBtn.disabled = false;
				statusText.textContent = (err && err.message) ? err.message : _('Failed to load OpenWrt devices.');
			});
		}

		const manualCard = E('div', { class: 'cbi-section sb-hero-card', style: 'margin-bottom: 14px;' }, [
			E('h4', { style: 'margin: 0 0 8px 0;' }, '➕ ' + _('Add Manual Device / Subnet Rule (IP, CIDR, or MAC)')),
			E('div', { style: 'display: grid; grid-template-columns: repeat(auto-fit, minmax(180px, 1fr)); gap: 10px; align-items: end;' }, [
				E('div', { style: 'display: flex; flex-direction: column; gap: 4px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px;' }, _('Label / Name')),
					manNameInput
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 4px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px;' }, _('IP / CIDR / MAC')),
					manTargetInput
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 4px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px;' }, _('Traffic Mode')),
					manModeSel
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 4px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px;' }, _('Proxy Node')),
					manNodeSel
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 4px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px;' }, _('Ports / Protocol')),
					manPortModeSel
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 4px;' }, [
					manPortsInput,
					addRuleBtn
				])
			])
		]);

		const devicesCard = E('div', { class: 'cbi-section sb-hero-card' }, [
			E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 10px;' }, [
				E('div', {}, [
					E('h3', { style: 'margin: 0 0 4px 0;' }, '🛡️ ' + _('OpenWrt Connected Devices & Access Control')),
					E('p', { class: 'cbi-section-descr', style: 'margin: 0;' }, _('Inspect every device connected to OpenWrt and control its traffic mode, outbound node, and allowed/bypassed ports.'))
				]),
				refreshBtn
			]),
			E('div', { class: 'sb-stats-grid', style: 'margin-top: 12px;' }, [
				E('div', { class: 'sb-stat-pill' }, [
					E('span', { class: 'sb-stat-label' }, _('Devices & Rules')),
					totalVal
				]),
				E('div', { class: 'sb-stat-pill' }, [
					E('span', { class: 'sb-stat-label' }, _('Online')),
					onlineVal
				]),
				E('div', { class: 'sb-stat-pill' }, [
					E('span', { class: 'sb-stat-label' }, _('Active ACL Rules')),
					rulesVal
				]),
				E('div', { class: 'sb-stat-pill' }, [
					E('span', { class: 'sb-stat-label' }, _('Active Router Node')),
					activeNodeVal
				])
			]),
			fakeipHintBox,
			E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 8px; margin-top: 12px;' }, [
				filterInput,
				statusText
			]),
			E('div', { class: 'sb-table-wrap', style: 'max-height: 520px; margin-top: 10px;' }, [
				E('table', { class: 'sb-table' }, [
					E('thead', {}, [
						E('tr', {}, [
							E('th', {}, _('Device / MAC')),
							E('th', {}, _('IPs & Activity')),
							E('th', {}, _('Traffic Mode')),
							E('th', {}, _('Outbound Node')),
							E('th', {}, _('Ports / Protocol')),
							E('th', { style: 'text-align: end;' }, _('Action'))
						])
					]),
					tableBody
				])
			])
		]);

		renderDevicesData(initialDevices);

		return E('div', { class: 'cbi-map' }, [
			E('h2', {}, _('Access Control & Device Routing')),
			E('div', { class: 'cbi-map-descr' }, _('Per-device traffic policy, node selection, and port/protocol filtering for LAN & Wi-Fi clients.')),
			manualCard,
			devicesCard,
			sb.renderMobileDock('acl')
		]);
	}
});
