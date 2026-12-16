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
			sb.getConnections()
		]);
	},

	render: function(data) {
		const features = data[0] || {};
		const initialLogs = (data[1] && data[1].logs) ? data[1].logs : (Array.isArray(data[1]) ? data[1] : []);
		const initialConns = data[2] || {};
		let isLogEnabled = (features.log_enabled !== false && features.log_level !== 'off');

		// 1. Live Active Connections Sub-tab
		const connTotalVal = E('span', { class: 'sb-stat-value', style: 'color: #3b82f6;' }, '-');
		const connDlVal = E('span', { class: 'sb-stat-value', style: 'color: #10b981;' }, '-');
		const connUlVal = E('span', { class: 'sb-stat-value', style: 'color: #38bdf8;' }, '-');
		const connTableBody = E('tbody', {});
		const connStatusText = E('div', { class: 'sb-muted', style: 'font-size: 12px; margin-top: 10px;' }, _('Loading active connections...'));
		let isConnExpanded = true;
		let lastConnTotal = 0;

		const connCollapsibleBody = E('div', { style: 'display: block;' }, [
			connStatusText,
			E('div', { class: 'sb-table-wrap', style: 'max-height: 440px;' }, [
				E('table', { class: 'sb-table' }, [
					E('thead', {}, [
						E('tr', {}, [
							E('th', {}, _('Destination')),
							E('th', {}, _('Client')),
							E('th', {}, _('Route Chain')),
							E('th', {}, _('Traffic')),
							E('th', { style: 'text-align: right;' }, _('Action'))
						])
					]),
					connTableBody
				])
			])
		]);

		let subTabs = null;

		function syncConnToggleLabel() {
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
					style: 'min-height: 28px; padding: 3px 9px; font-size: 12px;',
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

				connTableBody.appendChild(E('tr', {}, [
					E('td', { style: 'word-break: break-all; font-family: monospace;' }, [
						E('div', { style: 'font-weight: 600;' }, c.dst || '-'),
						E('div', { class: 'sb-muted', style: 'font-size: 11px;' }, ((c.network || '').toUpperCase() + (c.type ? (' · ' + c.type) : '')))
					]),
					E('td', { style: 'font-family: monospace; white-space: nowrap;' }, c.src || '-'),
					E('td', {}, [
						E('div', { style: 'font-weight: 600; color: #3b82f6;' }, c.chains || '-'),
						E('div', { class: 'sb-muted', style: 'font-size: 11px;' }, c.rule || '')
					]),
					E('td', { style: 'white-space: nowrap; font-family: monospace;' }, [
						E('div', { style: 'color: #10b981;' }, '↓ ' + sb.formatBytes(c.download || 0)),
						E('div', { style: 'color: #38bdf8;' }, '↑ ' + sb.formatBytes(c.upload || 0))
					]),
					E('td', { style: 'text-align: right;' }, [closeOneBtn])
				]));
			});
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

		const connCloseAllBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn sb-power-stop',
			style: 'min-height: 38px; font-size: 13px;',
			click: function() {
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
		}, '🗑️ ' + _('Close All'));

		const connectionsCard = E('div', { class: 'cbi-section sb-hero-card' }, [
			E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 10px;' }, [
				E('div', {}, [
					E('h3', { style: 'margin: 0 0 4px 0;' }, '📡 ' + _('Live Active Connections')),
					E('p', { class: 'cbi-section-descr', style: 'margin: 0;' }, _('Inspect real-time LAN flows, outbound routing chains, and close stuck sockets.'))
				]),
				E('div', { class: 'sb-card-actions' }, [
					connToggleBtn,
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
			E('span', { style: 'margin-right: 4px;' }, '🧹'),
			_('Clear Display')
		]);

		const pre = E('pre', {
			class: 'sb-code-pre',
			style: 'height: 480px; max-height: 62vh; overflow-y: scroll;'
		}, isLogEnabled ? ((initialLogs && initialLogs.length > 0) ? initialLogs.join('\n') : _('No logs available yet...')) : _('(Logging is disabled. Click "Turn ON Logging" above to stream real-time logs.)'));

		const statusDesc = E('p', { class: 'sb-muted', style: 'margin: 0; font-size: 12px;' },
			isLogEnabled
				? _('Capturing events into system buffer. Turning off saves memory allocations.')
				: _('Zero-overhead mode active. Sing-box emits no logs and saves memory.')
		);

		const controlCard = E('div', {
			class: 'sb-hero-card',
			style: 'margin-bottom: 14px; display: flex; flex-wrap: wrap; align-items: center; justify-content: space-between; gap: 12px; padding: 14px 18px; border-left: 4px solid ' + (isLogEnabled ? '#10b981' : '#f59e0b') + ';'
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
				clearBtn
			])
		]);

		function syncLogVisual(enabledState) {
			isLogEnabled = enabledState;
			controlCard.style.borderLeft = '4px solid ' + (enabledState ? '#10b981' : '#f59e0b');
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

		subTabs = sb.createSubTabs([
			{
				id: 'connections',
				label: '📡 ' + _('Connections') + ((initialConns && initialConns.total > 0) ? (' (' + initialConns.total + ')') : ''),
				content: [connectionsCard],
				onActivate: function() { loadConnections(); }
			},
			{
				id: 'logs',
				label: '📜 ' + _('Live Logs'),
				content: [controlCard, E('div', { class: 'cbi-section' }, [pre])],
				onActivate: function() {
					if (!isLogEnabled) return;
					sb.getLogs(150).then(function(lres) {
						const lines = (lres && lres.logs) ? lres.logs : (Array.isArray(lres) ? lres : []);
						if (lines && lines.length > 0) {
							pre.textContent = lines.join('\n');
							pre.scrollTop = pre.scrollHeight;
						}
					}).catch(function(err) {
						ui.addNotification(null, E('p', {}, (err && err.message) ? err.message : _('Failed to load logs.')));
					});
				}
			}
		], 'connections');

		renderConnectionsData(initialConns);

		let lastLogPollErr = false;
		poll.add(function() {
			if (typeof document !== 'undefined' && document.visibilityState === 'hidden') return Promise.resolve();
			if (!isLogEnabled || subTabs.getActive() !== 'logs') return Promise.resolve();
			return sb.getLogs(150).then(function(res) {
				lastLogPollErr = false;
				const lines = (res && res.logs) ? res.logs : (Array.isArray(res) ? res : []);
				if (lines && lines.length > 0) {
					const nearBottom = (pre.scrollHeight - pre.scrollTop - pre.clientHeight) < 40;
					pre.textContent = lines.join('\n');
					if (nearBottom) {
						pre.scrollTop = pre.scrollHeight;
					}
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
