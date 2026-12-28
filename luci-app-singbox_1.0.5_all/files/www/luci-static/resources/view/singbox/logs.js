'use strict';
'require view';
'require poll';
'require ui';
'require singbox.common as sb';

return view.extend({
	load: function() {
		return Promise.all([
			sb.getFeatures(),
			sb.getLogs(150),
			sb.getConnections(),
			sb.getLanDevices()
		]);
	},

	render: function(data) {
		const features = data[0] || {};
		const initialLogs = (data[1] && data[1].logs) ? data[1].logs : (Array.isArray(data[1]) ? data[1] : []);
		const initialConns = data[2] || {};
		const initialDevices = data[3] || {};
		let isLogEnabled = (features.log_enabled !== false && features.log_level !== 'off');

		// 1. Live Active Connections Sub-tab
		const connTotalVal = E('span', { class: 'sb-stat-value', style: 'color: var(--sb-link);' }, '-');
		const connDlVal = E('span', { class: 'sb-stat-value', style: 'color: var(--sb-accent-ok);' }, '-');
		const connUlVal = E('span', { class: 'sb-stat-value', style: 'color: var(--sb-accent-info);' }, '-');
		const connTableBody = E('tbody', {});
		const connStatusText = E('div', { class: 'sb-muted', 'aria-live': 'polite', style: 'font-size: 12px; margin-top: 10px;' }, _('Loading active connections...'));
		let isConnExpanded = true;
		let lastConnTotal = 0;
		let connAutoRefresh = false;

		const connFilterInput = E('input', {
			type: 'text',
			class: 'cbi-input-text sb-large-input',
			'aria-label': _('Filter connections'),
			placeholder: _('🔍 Filter by host, client IP, or route...'),
			style: 'max-width: 300px; min-height: 38px; font-size: 13px; margin-top: 10px;',
			input: function() { applyConnFilter(); }
		});

		function applyConnFilter() {
			const q = connFilterInput.value.toLowerCase().trim();
			connTableBody.querySelectorAll('tr').forEach(function(tr) {
				const txt = (tr.dataset.search || tr.textContent || '').toLowerCase();
				tr.style.display = (!q || txt.indexOf(q) >= 0) ? '' : 'none';
			});
		}

		const connCollapsibleBody = E('div', { id: 'sb-conn-table-wrap', style: 'display: block;' }, [
			E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 8px;' }, [
				connFilterInput,
				connStatusText
			]),
			E('div', { class: 'sb-table-wrap', style: 'max-height: 440px;' }, [
				E('table', { class: 'sb-table' }, [
					E('thead', {}, [
						E('tr', {}, [
							E('th', {}, _('Destination')),
							E('th', {}, _('Client')),
							E('th', {}, _('Route Chain')),
							E('th', {}, _('Traffic')),
							E('th', { style: 'text-align: end;' }, _('Action'))
						])
					]),
					connTableBody
				])
			])
		]);

		let subTabs = null;

		function syncConnToggleLabel() {
			connToggleBtn.setAttribute('aria-expanded', isConnExpanded ? 'true' : 'false');
			if (isConnExpanded) {
				connToggleBtn.textContent = '▲ ' + _('Collapse Table');
			} else {
				connToggleBtn.textContent = '▼ ' + _('Expand Table') + (lastConnTotal > 0 ? (' (' + lastConnTotal + ')') : '');
			}
			if (subTabs) {
				subTabs.setLabel('connections', '📡 ' + _('Connections') + (lastConnTotal > 0 ? (' (' + lastConnTotal + ')') : ''));
			}
		}

		const connToggleBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn',
			'aria-expanded': 'true',
			'aria-controls': 'sb-conn-table-wrap',
			style: 'min-height: 38px; font-size: 13px;',
			click: function() {
				isConnExpanded = !isConnExpanded;
				connCollapsibleBody.style.display = isConnExpanded ? 'block' : 'none';
				syncConnToggleLabel();
			}
		}, '▲ ' + _('Collapse Table'));

		function renderConnectionsData(res) {
			connTableBody.innerHTML = '';
			if (!res || !res.running) {
				lastConnTotal = 0;
				connTotalVal.textContent = '0';
				connDlVal.textContent = '-';
				connUlVal.textContent = '-';
				connStatusText.textContent = _('Sing-box core is stopped or Clash API unreachable.');
				syncConnToggleLabel();
				return;
			}
			lastConnTotal = res.total || 0;
			connTotalVal.textContent = String(lastConnTotal);
			connDlVal.textContent = sb.formatBytes(res.download_total || 0);
			connUlVal.textContent = sb.formatBytes(res.upload_total || 0);
			syncConnToggleLabel();

			const list = res.connections || [];
			if (list.length === 0) {
				connStatusText.textContent = _('No active network connections at this moment.');
				return;
			}
			connStatusText.textContent = _('Showing top ') + list.length + _(' of ') + (res.total || list.length) + _(' active flows sorted by volume.');

			list.forEach(function(c) {
				const closeOneBtn = E('button', {
					type: 'button',
					class: 'sb-touch-btn sb-power-stop',
					style: 'min-height: 36px; min-width: 36px; padding: 4px 10px; font-size: 13px;',
					title: _('Close connection'),
					'aria-label': _('Close connection'),
					click: function() {
						closeOneBtn.disabled = true;
						sb.closeConnection(c.id).then(function(res) {
							if (res && res.success === false) {
								closeOneBtn.disabled = false;
								ui.addNotification(null, E('p', {}, res.error || _('Failed to close connection.')));
								return;
							}
							loadConnections();
						}).catch(function(err) {
							closeOneBtn.disabled = false;
							ui.addNotification(null, E('p', {}, (err && err.message) ? err.message : _('Failed to close connection.')));
						});
					}
				}, '✕');

				connTableBody.appendChild(E('tr', {
					'data-search': [c.dst || '', c.src || '', c.chains || '', c.rule || ''].join(' ')
				}, [
					E('td', { style: 'word-break: break-all; font-family: monospace; direction: ltr;' }, [
						E('div', { style: 'font-weight: 600;' }, c.dst || '-'),
						E('div', { class: 'sb-muted', style: 'font-size: 11px;' }, ((c.network || '').toUpperCase() + (c.type ? (' · ' + c.type) : '')))
					]),
					E('td', { style: 'font-family: monospace; white-space: nowrap; direction: ltr;' }, c.src || '-'),
					E('td', {}, [
						E('div', { style: 'font-weight: 600; color: var(--sb-link);' }, c.chains || '-'),
						E('div', { class: 'sb-muted', style: 'font-size: 11px;' }, c.rule || '')
					]),
					E('td', { style: 'white-space: nowrap; font-family: monospace; direction: ltr;' }, [
						E('div', { style: 'color: var(--sb-accent-ok);' }, '↓ ' + sb.formatBytes(c.download || 0)),
						E('div', { style: 'color: var(--sb-accent-info);' }, '↑ ' + sb.formatBytes(c.upload || 0))
					]),
					E('td', { style: 'text-align: end;' }, [closeOneBtn])
				]));
			});
			applyConnFilter();
		}

		function loadConnections() {
			connRefreshBtn.disabled = true;
			return sb.getConnections().then(function(res) {
				connRefreshBtn.disabled = false;
				renderConnectionsData(res);
			}).catch(function(err) {
				connRefreshBtn.disabled = false;
				connStatusText.textContent = (err && err.message) ? err.message : _('Failed to query connections.');
			});
		}

		const connRefreshBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn sb-touch-btn-primary',
			style: 'min-height: 38px; font-size: 13px;',
			click: function() { loadConnections(); }
		}, '🔄 ' + _('Refresh'));

		const connAutoBtn = E('button', {
			type: 'button',
			'aria-pressed': 'false',
			class: 'sb-touch-btn sb-touch-btn-secondary',
			style: 'min-height: 38px; font-size: 13px;',
			click: function() {
				connAutoRefresh = !connAutoRefresh;
				connAutoBtn.setAttribute('aria-pressed', connAutoRefresh ? 'true' : 'false');
				connAutoBtn.className = 'sb-touch-btn ' + (connAutoRefresh ? 'sb-touch-btn-primary' : 'sb-touch-btn-secondary');
				connAutoBtn.textContent = connAutoRefresh ? ('⏸ ' + _('Auto (3s): ON')) : ('▶ ' + _('Auto (3s): OFF'));
			}
		}, '▶ ' + _('Auto (3s): OFF'));

		const connCloseAllBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn sb-power-stop',
			style: 'min-height: 38px; font-size: 13px;',
			click: function() {
				ui.showModal(_('Close All Connections?'), [
					E('p', {}, _('This will immediately terminate all active proxy connections across your LAN.')),
					E('div', { class: 'right', style: 'display: flex; justify-content: flex-end; gap: 8px; margin-top: 16px;' }, [
						E('button', { type: 'button', class: 'cbi-button cbi-button-neutral', click: ui.hideModal }, _('Cancel')),
						E('button', {
							type: 'button',
							class: 'sb-touch-btn sb-power-stop',
							click: function() {
								ui.hideModal();
								connCloseAllBtn.disabled = true;
								sb.closeConnection('all').then(function(res) {
									connCloseAllBtn.disabled = false;
									if (res && res.success === false) {
										ui.addNotification(null, E('p', {}, res.error || _('Failed to close connections.')));
										return;
									}
									ui.addNotification(null, E('p', {}, _('All active connections closed.')), 'info');
									loadConnections();
								}).catch(function(err) {
									connCloseAllBtn.disabled = false;
									ui.addNotification(null, E('p', {}, (err && err.message) ? err.message : _('Failed to close connections.')));
								});
							}
						}, _('Close All'))
					])
				]);
			}
		}, '🗑️ ' + _('Close All'));

		const connectionsCard = E('div', { class: 'cbi-section sb-hero-card' }, [
			E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 10px;' }, [
				E('div', {}, [
					E('h3', { style: 'margin: 0 0 4px 0;' }, '📡 ' + _('Live Active Connections')),
					E('p', { class: 'cbi-section-descr', style: 'margin: 0;' }, _('Inspect real-time LAN flows, outbound routing chains, and close stuck sockets.'))
				]),
				E('div', { class: 'sb-card-actions' }, [
					connToggleBtn,
					connAutoBtn,
					connRefreshBtn,
					connCloseAllBtn
				])
			]),
			E('div', { class: 'sb-stats-grid', style: 'margin-top: 12px;' }, [
				E('div', { class: 'sb-stat-pill' }, [
					E('span', { class: 'sb-stat-label' }, _('Active Flows')),
					connTotalVal
				]),
				E('div', { class: 'sb-stat-pill' }, [
					E('span', { class: 'sb-stat-label' }, _('Session Download')),
					connDlVal
				]),
				E('div', { class: 'sb-stat-pill' }, [
					E('span', { class: 'sb-stat-label' }, _('Session Upload')),
					connUlVal
				])
			]),
			connCollapsibleBody
		]);

		// 2. Live Logs Sub-tab
		const statusDot = E('span', { style: 'font-size: 8px;' }, isLogEnabled ? '●' : '○');
		const statusText = E('span', {}, isLogEnabled ? _('Recording Active') + ' (' + (features.log_level || 'warn').toUpperCase() + ')' : _('Disabled (RAM Saver Active)'));
		const statusPill = E('span', {
			class: 'sb-stat-value',
			style: 'display: inline-flex; align-items: center; gap: 6px; font-size: 13px; font-weight: 600; padding: 4px 10px; border-radius: 9999px; ' +
				(isLogEnabled ? 'background: rgba(16, 185, 129, 0.15); color: #10b981; border: 1px solid rgba(16, 185, 129, 0.3);' : 'background: rgba(245, 158, 11, 0.15); color: #f59e0b; border: 1px solid rgba(245, 158, 11, 0.3);')
		}, [
			statusDot,
			statusText
		]);

		const toggleIcon = E('span', { style: 'margin-right: 6px;' }, isLogEnabled ? '🛑' : '▶️');
		const toggleLabel = E('span', {}, isLogEnabled ? _('Turn OFF Logging (Save RAM)') : _('Turn ON Logging'));
		const toggleBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn ' + (isLogEnabled ? 'sb-touch-btn-secondary' : 'sb-touch-btn-primary'),
			style: 'padding: 8px 16px; font-size: 13px; font-weight: 600; min-height: 38px;'
		}, [
			toggleIcon,
			toggleLabel
		]);

		const clearBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn sb-touch-btn-secondary',
			style: 'padding: 8px 14px; font-size: 13px; min-height: 38px;'
		}, [
			E('span', { style: 'margin-inline-end: 4px;' }, '🧹'),
			_('Clear Display')
		]);

		let isLogPaused = false;
		let lastLogLines = initialLogs.slice();

		const logFilterInput = E('input', {
			type: 'text',
			class: 'cbi-input-text sb-large-input',
			'aria-label': _('Filter logs'),
			placeholder: _('🔍 Filter log keyword or level (e.g. error, dns)...'),
			style: 'max-width: 340px; min-height: 38px; font-size: 13px; margin-bottom: 8px;',
			input: function() { renderLogLines(lastLogLines, true); }
		});

		const pauseLogBtn = E('button', {
			type: 'button',
			'aria-pressed': 'false',
			class: 'sb-touch-btn sb-touch-btn-secondary',
			style: 'padding: 8px 14px; font-size: 13px; min-height: 38px;',
			click: function() {
				isLogPaused = !isLogPaused;
				pauseLogBtn.setAttribute('aria-pressed', isLogPaused ? 'true' : 'false');
				pauseLogBtn.textContent = isLogPaused ? ('▶ ' + _('Resume')) : ('⏸ ' + _('Pause'));
			}
		}, '⏸ ' + _('Pause'));

		const copyLogBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn sb-touch-btn-secondary',
			style: 'padding: 8px 14px; font-size: 13px; min-height: 38px;',
			click: function() {
				const txt = pre.textContent || '';
				if (navigator.clipboard && navigator.clipboard.writeText) {
					navigator.clipboard.writeText(txt).then(function() {
						ui.addNotification(null, E('p', {}, _('Logs copied to clipboard.')), 'info');
					}).catch(function() {
						ui.addNotification(null, E('p', {}, _('Clipboard permission denied.')));
					});
				}
			}
		}, '📋 ' + _('Copy'));

		const pre = E('pre', {
			class: 'sb-code-pre',
			style: 'height: 480px; max-height: 62vh; overflow-y: scroll;'
		}, isLogEnabled ? ((initialLogs && initialLogs.length > 0) ? initialLogs.join('\n') : _('No logs available yet...')) : _('(Logging is disabled. Click "Turn ON Logging" above to stream real-time logs.)'));

		function renderLogLines(lines, force) {
			lastLogLines = Array.isArray(lines) ? lines : [];
			const q = logFilterInput.value.toLowerCase().trim();
			const filtered = q ? lastLogLines.filter(function(l) { return String(l || '').toLowerCase().indexOf(q) >= 0; }) : lastLogLines;
			const nextTxt = filtered.length > 0 ? filtered.join('\n') : _('No matching logs...');
			if (force || pre.textContent !== nextTxt) {
				const nearBottom = (pre.scrollHeight - pre.scrollTop - pre.clientHeight) < 40;
				pre.textContent = nextTxt;
				if (nearBottom) pre.scrollTop = pre.scrollHeight;
			}
		}

		const statusDesc = E('p', { class: 'sb-muted', style: 'margin: 0; font-size: 12px;' },
			isLogEnabled
				? _('Capturing events into system buffer. Turning off saves memory allocations.')
				: _('Zero-overhead mode active. Sing-box emits no logs and saves memory.')
		);

		const controlCard = E('div', {
			class: 'sb-hero-card',
			style: 'margin-bottom: 14px; display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 12px; padding: 14px 18px; border-inline-start: 4px solid ' + (isLogEnabled ? 'var(--sb-accent-ok)' : 'var(--sb-accent-warn)') + ';'
		}, [
			E('div', { style: 'display: flex; flex-direction: column; gap: 4px;' }, [
				E('div', { style: 'display: flex; align-items: center; flex-wrap: wrap; gap: 10px;' }, [
					E('h4', { style: 'margin: 0; font-size: 15px;' }, '📋 ' + _('Logging Engine Status')),
					statusPill
				]),
				statusDesc
			]),
			E('div', { class: 'sb-card-actions' }, [
				toggleBtn,
				pauseLogBtn,
				copyLogBtn,
				clearBtn
			])
		]);

		function syncLogVisual(enabledState) {
			isLogEnabled = enabledState;
			controlCard.style.borderInlineStart = '4px solid ' + (enabledState ? 'var(--sb-accent-ok)' : 'var(--sb-accent-warn)');
			statusPill.style.background = enabledState ? 'rgba(16, 185, 129, 0.15)' : 'rgba(245, 158, 11, 0.15)';
			statusPill.style.color = enabledState ? '#10b981' : '#f59e0b';
			statusPill.style.border = enabledState ? '1px solid rgba(16, 185, 129, 0.3)' : '1px solid rgba(245, 158, 11, 0.3)';
			statusDot.textContent = enabledState ? '●' : '○';
			statusText.textContent = enabledState ? _('Recording Active') + ' (' + (features.log_level || 'warn').toUpperCase() + ')' : _('Disabled (RAM Saver Active)');
			statusDesc.textContent = enabledState
				? _('Capturing events into system buffer. Turning off saves memory allocations.')
				: _('Zero-overhead mode active. Sing-box emits no logs and saves memory.');
			toggleBtn.className = 'sb-touch-btn ' + (enabledState ? 'sb-touch-btn-secondary' : 'sb-touch-btn-primary');
			toggleIcon.textContent = enabledState ? '🛑' : '▶️';
			toggleLabel.textContent = enabledState ? _('Turn OFF Logging (Save RAM)') : _('Turn ON Logging');
		}

		clearBtn.addEventListener('click', function() {
			pre.textContent = '';
		});

		toggleBtn.addEventListener('click', function() {
			const nextState = !isLogEnabled;
			toggleBtn.disabled = true;
			toggleLabel.textContent = _('Applying...');

			ui.showModal(_('Updating Log Engine...'), [
				E('p', { class: 'spinning' }, nextState ? _('Enabling Sing-box logging and restarting service...') : _('Disabling logs and freeing RAM memory...'))
			]);

			sb.toggleLog(nextState).then(function(res) {
				ui.hideModal();
				toggleBtn.disabled = false;
				if (res && res.success) {
					syncLogVisual(nextState);
					ui.addNotification(null, E('p', {}, nextState ? _('Logging enabled successfully.') : _('Logging disabled. Router RAM usage optimized.')), 'info');
					if (nextState) {
						sb.getLogs(150).then(function(lres) {
							const lines = (lres && lres.logs) ? lres.logs : (Array.isArray(lres) ? lres : []);
							pre.textContent = (lines && lines.length > 0) ? lines.join('\n') : _('No logs available yet...');
						}).catch(function(err) {
							ui.addNotification(null, E('p', {}, (err && err.message) ? err.message : _('Failed to fetch logs.')));
						});
					} else {
						pre.textContent = _('(Logging is disabled. Click "Turn ON Logging" above to stream real-time logs.)');
					}
				} else {
					syncLogVisual(isLogEnabled);
					ui.addNotification(null, E('p', {}, (res && res.error) ? res.error : _('Failed to toggle logging.')));
				}
			}).catch(function(err) {
				ui.hideModal();
				toggleBtn.disabled = false;
				syncLogVisual(isLogEnabled);
				ui.addNotification(null, E('p', {}, err.message || err));
			});
		});

		const devTotalVal = E('span', { class: 'sb-stat-value', style: 'color: var(--sb-link);' }, '-');
		const devOnlineVal = E('span', { class: 'sb-stat-value', style: 'color: var(--sb-accent-ok);' }, '-');
		const devRulesVal = E('span', { class: 'sb-stat-value', style: 'color: var(--sb-accent-info);' }, '-');
		const devTableBody = E('tbody', {});
		const devStatusText = E('div', { class: 'sb-muted', 'aria-live': 'polite', style: 'font-size: 12px; margin-top: 10px;' }, _('Loading connected LAN devices...'));

		const devFilterInput = E('input', {
			type: 'text',
			class: 'cbi-input-text sb-large-input',
			'aria-label': _('Filter devices'),
			placeholder: _('🔍 Filter by hostname, IP, MAC, or route...'),
			style: 'max-width: 300px; min-height: 38px; font-size: 13px; margin-top: 10px;',
			input: function() { applyDevFilter(); }
		});

		function applyDevFilter() {
			const q = devFilterInput.value.toLowerCase().trim();
			devTableBody.querySelectorAll('tr').forEach(function(tr) {
				const txt = (tr.dataset.search || tr.textContent || '').toLowerCase();
				tr.style.display = (!q || txt.indexOf(q) >= 0) ? '' : 'none';
			});
		}

		function buildPolicySelect(curPolicy, nodeTags) {
			const sel = E('select', {
				class: 'cbi-input-select sb-large-input',
				style: 'min-width: 190px; min-height: 38px; font-size: 13px;'
			}, [
				E('option', { value: 'default' }, '🌐 ' + _('Default (Smart Route)')),
				E('option', { value: 'proxy' }, '🚀 ' + _('Force All Proxy')),
				E('option', { value: 'direct' }, '🇮🇷 ' + _('Direct (Bypass Proxy)')),
				E('option', { value: 'block' }, '🚫 ' + _('Block Internet'))
			]);
			const tags = Array.isArray(nodeTags) ? nodeTags : [];
			let hasCurNode = false;
			if (tags.length > 0) {
				const grp = E('optgroup', { label: _('Specific Proxy Node') }, []);
				tags.forEach(function(t) {
					const val = 'node:' + t;
					if (val === curPolicy) hasCurNode = true;
					grp.appendChild(E('option', { value: val }, '📡 ' + t));
				});
				sel.appendChild(grp);
			}
			if (curPolicy && curPolicy.indexOf('node:') === 0 && !hasCurNode) {
				sel.appendChild(E('option', { value: curPolicy }, '📡 ' + curPolicy.slice(5) + ' (' + _('Missing') + ')'));
			}
			sel.value = curPolicy || 'default';
			return sel;
		}

		function renderDevicesData(res) {
			devTableBody.innerHTML = '';
			const list = (res && Array.isArray(res.devices)) ? res.devices : [];
			const nodeTags = (res && Array.isArray(res.node_tags)) ? res.node_tags : [];
			let onlineCnt = 0;
			let customCnt = 0;
			list.forEach(function(d) {
				if (d.online) onlineCnt++;
				if (d.policy && d.policy !== 'default') customCnt++;
			});
			devTotalVal.textContent = String(list.length);
			devOnlineVal.textContent = String(onlineCnt);
			devRulesVal.textContent = String(customCnt);
			if (subTabs) {
				subTabs.setLabel('devices', '📱 ' + _('Devices') + (list.length > 0 ? (' (' + list.length + ')') : ''));
			}

			if (list.length === 0) {
				devStatusText.textContent = _('No LAN devices found in DHCP leases or neighbor table.');
				return;
			}
			devStatusText.textContent = _('Detected ') + list.length + _(' device(s). Custom rules automatically follow DHCP IP changes via MAC.');

			list.forEach(function(d) {
				const polSelect = buildPolicySelect(d.policy || 'default', nodeTags);
				const applyBtn = E('button', {
					type: 'button',
					class: 'sb-touch-btn sb-touch-btn-primary',
					style: 'min-height: 36px; padding: 4px 12px; font-size: 13px;',
					click: function() {
						const nextPol = polSelect.value;
						applyBtn.disabled = true;
						applyBtn.textContent = _('Applying...');
						sb.saveDevicePolicy(d.mac || '', d.ip || '', d.name || '', nextPol).then(function(r) {
							applyBtn.disabled = false;
							applyBtn.textContent = _('Apply');
							if (r && r.success) {
								ui.addNotification(null, E('p', {}, '✓ ' + (d.name || d.ip || d.mac) + ': ' + nextPol), 'info');
								loadDevices();
							} else {
								ui.addNotification(null, E('p', {}, (r && r.error) ? r.error : _('Failed to apply device rule.')));
							}
						}).catch(function(err) {
							applyBtn.disabled = false;
							applyBtn.textContent = _('Apply');
							ui.addNotification(null, E('p', {}, err.message || err));
						});
					}
				}, _('Apply'));

				const onlineBadge = E('span', {
					style: 'display: inline-block; font-size: 11px; font-weight: 600; padding: 2px 7px; border-radius: 9999px; margin-inline-start: 6px; ' +
						(d.online ? 'background: rgba(16, 185, 129, 0.15); color: #10b981;' : 'background: rgba(107, 114, 128, 0.18); color: #9ca3af;')
				}, d.online ? _('Online') : _('Offline'));

				const ipText = (Array.isArray(d.ips) && d.ips.length > 0) ? d.ips.join(', ') : (d.ip || '-');
				const trafficTotal = (d.download || 0) + (d.upload || 0);

				devTableBody.appendChild(E('tr', {
					'data-search': [d.name || '', ipText, d.mac || '', d.policy || ''].join(' ')
				}, [
					E('td', {}, [
						E('div', { style: 'font-weight: 600;' }, [
							document.createTextNode(d.name || _('Unnamed Device')),
							onlineBadge
						]),
						E('div', { class: 'sb-muted', style: 'font-size: 11px; font-family: monospace; direction: ltr;' }, (d.mac || 'no-mac') + (d.iface ? (' · ' + d.iface) : ''))
					]),
					E('td', { style: 'font-family: monospace; font-size: 12px; direction: ltr; word-break: break-all;' }, ipText),
					E('td', { style: 'white-space: nowrap; font-family: monospace; direction: ltr; font-size: 12px;' }, [
						E('div', {}, String(d.connections || 0) + ' ' + _('flows')),
						E('div', { class: 'sb-muted', style: 'font-size: 11px;' }, trafficTotal > 0 ? ('↓' + sb.formatBytes(d.download || 0) + ' ↑' + sb.formatBytes(d.upload || 0)) : '-')
					]),
					E('td', {}, polSelect),
					E('td', { style: 'text-align: end;' }, [applyBtn])
				]));
			});
			applyDevFilter();
		}

		function loadDevices() {
			devRefreshBtn.disabled = true;
			return sb.getLanDevices().then(function(res) {
				devRefreshBtn.disabled = false;
				renderDevicesData(res);
			}).catch(function(err) {
				devRefreshBtn.disabled = false;
				devStatusText.textContent = (err && err.message) ? err.message : _('Failed to query LAN devices.');
			});
		}

		const devRefreshBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn sb-touch-btn-primary',
			style: 'min-height: 38px; font-size: 13px;',
			click: function() { loadDevices(); }
		}, '🔄 ' + _('Refresh Devices'));

		const devicesCard = E('div', { class: 'cbi-section sb-hero-card' }, [
			E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 10px;' }, [
				E('div', {}, [
					E('h3', { style: 'margin: 0 0 4px 0;' }, '📱 ' + _('Connected LAN Devices & Per-Device Routing')),
					E('p', { class: 'cbi-section-descr', style: 'margin: 0;' }, _('Inspect connected devices and choose whether each device uses Smart Route, Force Proxy, Direct WAN, Block, or a dedicated Proxy Node.'))
				]),
				devRefreshBtn
			]),
			E('div', { class: 'sb-stats-grid', style: 'margin-top: 12px;' }, [
				E('div', { class: 'sb-stat-pill' }, [
					E('span', { class: 'sb-stat-label' }, _('Total Devices')),
					devTotalVal
				]),
				E('div', { class: 'sb-stat-pill' }, [
					E('span', { class: 'sb-stat-label' }, _('Online')),
					devOnlineVal
				]),
				E('div', { class: 'sb-stat-pill' }, [
					E('span', { class: 'sb-stat-label' }, _('Custom Rules')),
					devRulesVal
				])
			]),
			E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 8px;' }, [
				devFilterInput,
				devStatusText
			]),
			E('div', { class: 'sb-table-wrap', style: 'max-height: 460px;' }, [
				E('table', { class: 'sb-table' }, [
					E('thead', {}, [
						E('tr', {}, [
							E('th', {}, _('Device / MAC')),
							E('th', {}, _('IP Address')),
							E('th', {}, _('Activity')),
							E('th', {}, _('Route Policy')),
							E('th', { style: 'text-align: end;' }, _('Action'))
						])
					]),
					devTableBody
				])
			])
		]);

		subTabs = sb.createSubTabs([
			{
				id: 'connections',
				label: '📡 ' + _('Connections') + ((initialConns && initialConns.total > 0) ? (' (' + initialConns.total + ')') : ''),
				content: [connectionsCard],
				onActivate: function() { loadConnections(); }
			},
			{
				id: 'devices',
				label: '📱 ' + _('Devices') + ((initialDevices && Array.isArray(initialDevices.devices) && initialDevices.devices.length > 0) ? (' (' + initialDevices.devices.length + ')') : ''),
				content: [devicesCard],
				onActivate: function() { loadDevices(); }
			},
			{
				id: 'logs',
				label: '📜 ' + _('Live Logs'),
				content: [controlCard, E('div', { class: 'cbi-section' }, [logFilterInput, pre])],
				onActivate: function() {
					if (!isLogEnabled) return;
					sb.getLogs(150).then(function(lres) {
						const lines = (lres && lres.logs) ? lres.logs : (Array.isArray(lres) ? lres : []);
						if (lines && lines.length > 0) {
							renderLogLines(lines, false);
						}
					}).catch(function(err) {
						ui.addNotification(null, E('p', {}, (err && err.message) ? err.message : _('Failed to load logs.')));
					});
				}
			}
		], 'connections');

		renderConnectionsData(initialConns);
		renderDevicesData(initialDevices);

		let lastLogPollErr = false;
		poll.add(function() {
			if (typeof document !== 'undefined' && document.visibilityState === 'hidden') return Promise.resolve();
			if (subTabs.getActive() === 'connections' && connAutoRefresh) {
				return loadConnections();
			}
			if (!isLogEnabled || isLogPaused || subTabs.getActive() !== 'logs') return Promise.resolve();
			return sb.getLogs(150).then(function(res) {
				lastLogPollErr = false;
				const lines = (res && res.logs) ? res.logs : (Array.isArray(res) ? res : []);
				if (lines && lines.length > 0) {
					renderLogLines(lines, false);
				}
			}).catch(function(err) {
				if (!lastLogPollErr) {
					lastLogPollErr = true;
					ui.addNotification(null, E('p', {}, _('Log polling error: ') + ((err && err.message) ? err.message : err)));
				}
			});
		}, 3);

		return E('div', { class: 'cbi-map' }, [
			E('h2', {}, _('Activity, Connections & Logs')),
			E('div', { class: 'cbi-map-descr' }, _('Inspect active proxy connections per LAN client or monitor real-time Sing-box engine logs.')),
			subTabs.root,
			sb.renderMobileDock('logs')
		]);
	}
});
