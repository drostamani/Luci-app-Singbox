'use strict';
'require view';
'require ui';
'require singbox.common as sb';

return view.extend({
	load: function() {
		return Promise.all([
			sb.getCoreInfo(),
			sb.getFeatures(),
			sb.getDnsSettings(),
			sb.getProxySettings()
		]);
	},

	render: function(data) {
		const inf = data[0] || {};
		const feat = data[1] || {};
		const dnsCfg = data[2] || {};
		const proxyCfg = data[3] || {};

		const currentMode = (feat.mode === 'tun') ? 'tun' : 'tproxy';
		const currentLog = feat.log_level || 'warn';
		const currentLogEnabled = (feat.log_enabled !== false && feat.log_enabled !== '0');
		const currentIpv6Proxy = (feat.ipv6_proxy === true || feat.ipv6_proxy === 1 || feat.ipv6_proxy === '1');
		const currentDisableFakeIp = (feat.disable_fakeip !== false && feat.disable_fakeip !== 0 && feat.disable_fakeip !== '0');
		const isFullProfile = (inf.is_full_profile === true);

		// 1. Core Runtime Mode, IPv6 & Logging Card
		const coreResultBox = E('div', { style: 'margin-top: 12px;' });

		const modeSelect = E('select', {
			class: 'cbi-input-select sb-large-input',
			style: 'width: 100%; font-size: 14px;'
		}, [
			E('option', { value: 'tproxy' }, 'TProxy (' + _('Zero-Copy High Speed') + ')'),
			E('option', { value: 'tun' }, 'TUN (' + _('Virtual Interface') + ')')
		]);
		modeSelect.value = currentMode;

		const logEnabledSelect = E('select', {
			class: 'cbi-input-select sb-large-input',
			style: 'width: 100%; font-size: 14px;'
		}, [
			E('option', { value: '1' }, '🟢 ' + _('Enabled (Standard)')),
			E('option', { value: '0' }, '🔴 ' + _('Disabled (RAM Saver)'))
		]);
		logEnabledSelect.value = currentLogEnabled ? '1' : '0';

		const logSelect = E('select', {
			class: 'cbi-input-select sb-large-input',
			style: 'width: 100%; font-size: 14px;'
		}, [
			E('option', { value: 'warn' }, 'Warn (' + _('Recommended') + ')'),
			E('option', { value: 'info' }, 'Info'),
			E('option', { value: 'debug' }, 'Debug'),
			E('option', { value: 'trace' }, 'Trace'),
			E('option', { value: 'error' }, 'Error')
		]);
		logSelect.value = ['warn', 'info', 'debug', 'trace', 'error'].indexOf(currentLog) >= 0 ? currentLog : 'warn';

		const ipv6Select = E('select', {
			class: 'cbi-input-select sb-large-input',
			style: 'width: 100%; font-size: 14px;'
		}, [
			E('option', { value: '0' }, '🔴 ' + _('Disabled (IPv4 Only · Faster / Safe)')),
			E('option', { value: '1' }, '🟢 ' + _('Enabled (Dual-Stack IPv6 Tunnel)'))
		]);
		ipv6Select.value = currentIpv6Proxy ? '1' : '0';

		const fakeIpSelect = E('select', {
			class: 'cbi-input-select sb-large-input',
			style: 'width: 100%; font-size: 14px;'
		}, [
			E('option', { value: '1' }, '🎯 ' + _('Real-IP DNS (Recommended · Android Box/TV Safe)')),
			E('option', { value: '0' }, '🧪 ' + _('Keep Profile FakeIP (198.18.x / fc00::)'))
		]);
		fakeIpSelect.value = currentDisableFakeIp ? '1' : '0';

		const saveCoreBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn',
			style: 'min-height: 46px; font-size: 15px; background: linear-gradient(135deg, #10b981, #059669); color: #fff;',
			click: function() {
				const nextMode = modeSelect.value;
				const nextLog = logSelect.value;
				const nextLogEnabled = (logEnabledSelect.value === '1');
				const nextIpv6Proxy = (ipv6Select.value === '1');
				const nextDisableFakeIp = (fakeIpSelect.value === '1');
				saveCoreBtn.disabled = true;
				saveCoreBtn.textContent = _('Validating & Applying...');
				coreResultBox.innerHTML = '';

				sb.saveCoreSettings(nextMode, nextLog, nextLogEnabled, nextIpv6Proxy, nextDisableFakeIp).then(function(res) {
					saveCoreBtn.disabled = false;
					saveCoreBtn.replaceChildren(
						E('span', { style: 'margin-inline-end: 6px;' }, '💾'),
						document.createTextNode(_('Save & Apply'))
					);

					if (res && res.success) {
						coreResultBox.appendChild(E('div', {
							class: 'sb-stat-pill',
							style: 'border-inline-start: 4px solid var(--sb-accent-ok); color: var(--sb-accent-ok); background: rgba(16, 185, 129, 0.1);'
						}, [
							E('p', { style: 'margin: 0; font-weight: 600;' }, '✓ ' + _('Core settings saved and verified.')),
							E('p', { class: 'sb-muted', style: 'margin: 4px 0 0 0; font-size: 13px;' },
								_('Mode: ') + String(res.mode || nextMode).toUpperCase() + ' | ' +
								_('DNS: ') + (nextDisableFakeIp ? _('Real-IP') : _('FakeIP')) + ' | ' +
								_('IPv6 Proxy: ') + ((res.ipv6_proxy || nextIpv6Proxy) ? _('Enabled') : _('Disabled')) + ' | ' +
								_('Log: ') + (nextLogEnabled ? String(res.log_level || nextLog).toUpperCase() : 'OFF') +
								(res.restarted ? (' (' + _('Service Restarted') + ')') : ''))
						]));
					} else {
						const errMsg = (res && res.error) ? res.error : _('Failed to save core settings');
						coreResultBox.appendChild(E('div', {
							class: 'sb-stat-pill',
							style: 'border-inline-start: 4px solid var(--sb-accent-danger); color: var(--sb-accent-danger);'
						}, [E('p', { style: 'margin: 0; font-weight: 600;' }, '✗ ' + errMsg)]));
						ui.addNotification(null, E('p', {}, errMsg));
					}
				}).catch(function(err) {
					saveCoreBtn.disabled = false;
					saveCoreBtn.replaceChildren(
						E('span', { style: 'margin-inline-end: 6px;' }, '💾'),
						document.createTextNode(_('Save & Apply'))
					);
					ui.addNotification(null, E('p', {}, err.message || err));
				});
			}
		}, [
			E('span', { style: 'margin-right: 6px;' }, '💾'),
			_('Save & Apply')
		]);

		const coreSettingsCard = E('div', { class: 'cbi-section sb-hero-card' }, [
			E('h3', { style: 'margin: 0 0 6px 0;' }, '⚙️ ' + _('Core Runtime Mode & Logging')),
			E('p', { class: 'cbi-section-descr', style: 'margin: 0 0 12px 0;' }, _('Configure kernel packet interception mode (TProxy / TUN), IPv6 proxy tunneling, and memory-saving log switches.')),
			E('div', { style: 'display: grid; grid-template-columns: repeat(auto-fit, minmax(190px, 1fr)); gap: 12px; align-items: end;' }, [
				E('div', { style: 'display: flex; flex-direction: column; gap: 6px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, _('Proxy Mode')),
					modeSelect
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 6px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, _('Log Engine')),
					logEnabledSelect
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 6px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, _('Log Level')),
					logSelect
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 6px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, _('IPv6 Proxy Tunnel')),
					ipv6Select
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 6px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, _('Profile DNS Resolution')),
					fakeIpSelect
				]),
				saveCoreBtn
			]),
			E('p', { class: 'sb-muted', style: 'margin: 10px 0 0 0; font-size: 12px;' }, _('Real-IP DNS replaces FakeIP (198.18.x / fc00::) with real resolved IPs via your profile remote DNS so Android Box/TV, IPTV & streaming apps work without conflict.')),
			coreResultBox
		]);

		// 2. DNS Settings Card
		const remoteDnsInput = E('input', {
			type: 'text',
			class: 'cbi-input-text sb-large-input',
			value: dnsCfg.remote_dns || 'https://1.1.1.1/dns-query',
			disabled: isFullProfile,
			style: 'width: 100%; box-sizing: border-box; font-family: monospace; font-size: 13px;'
		});

		const directDnsInput = E('input', {
			type: 'text',
			class: 'cbi-input-text sb-large-input',
			value: dnsCfg.direct_dns || 'local',
			disabled: isFullProfile,
			style: 'width: 100%; box-sizing: border-box; font-family: monospace; font-size: 13px;'
		});

		const dnsStrategySelect = E('select', {
			class: 'cbi-input-select sb-large-input',
			disabled: isFullProfile,
			style: 'width: 100%; font-size: 14px;'
		}, [
			E('option', { value: 'prefer_ipv4' }, 'Prefer IPv4 (Recommended)'),
			E('option', { value: 'ipv4_only' }, 'IPv4 Only'),
			E('option', { value: 'prefer_ipv6' }, 'Prefer IPv6'),
			E('option', { value: 'ipv6_only' }, 'IPv6 Only')
		]);
		dnsStrategySelect.value = dnsCfg.dns_strategy || 'prefer_ipv4';

		const dnsHijackSelect = E('select', {
			class: 'cbi-input-select sb-large-input',
			disabled: isFullProfile,
			style: 'width: 100%; font-size: 14px;'
		}, [
			E('option', { value: '1' }, '🟢 ' + _('Enabled (Transparent Port 53 Hijack)')),
			E('option', { value: '0' }, '🔴 ' + _('Disabled'))
		]);
		dnsHijackSelect.value = (dnsCfg.dns_hijack === false) ? '0' : '1';

		const dnsResultBox = E('div', { style: 'margin-top: 12px;' });

		const saveDnsBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn sb-touch-btn-primary',
			style: 'min-height: 44px; font-size: 14px;',
			disabled: isFullProfile,
			click: function() {
				const rem = remoteDnsInput.value.trim() || 'https://1.1.1.1/dns-query';
				const dir = directDnsInput.value.trim() || 'local';
				const strat = dnsStrategySelect.value || 'prefer_ipv4';
				const hij = (dnsHijackSelect.value === '1');
				saveDnsBtn.disabled = true;
				saveDnsBtn.textContent = _('Saving & Validating DNS...');
				dnsResultBox.innerHTML = '';

				sb.saveDnsSettings(rem, dir, strat, hij).then(function(res) {
					saveDnsBtn.disabled = false;
					saveDnsBtn.innerHTML = '<span>💾</span> ' + _('Save DNS Settings');
					if (res && res.success) {
						dnsResultBox.appendChild(E('div', {
							class: 'sb-stat-pill',
							style: 'border-left: 4px solid #10b981; color: #10b981; background: rgba(16, 185, 129, 0.1);'
						}, '✓ ' + _('DNS settings saved and verified.') + (res.restarted ? (' (' + _('Service Restarted') + ')') : '')));
					} else {
						ui.addNotification(null, E('p', {}, (res && res.error) ? res.error : _('Failed to save DNS settings')));
					}
				}).catch(function(err) {
					saveDnsBtn.disabled = false;
					saveDnsBtn.innerHTML = '<span>💾</span> ' + _('Save DNS Settings');
					ui.addNotification(null, E('p', {}, err.message || err));
				});
			}
		}, [
			E('span', { style: 'margin-right: 6px;' }, '💾'),
			_('Save DNS Settings')
		]);

		const fullJsonBanner = isFullProfile ? E('div', {
			class: 'sb-stat-pill',
			style: 'border-left: 4px solid #3b82f6; margin-bottom: 12px; flex-direction: row; flex-wrap: wrap; justify-content: space-between; align-items: center; gap: 10px;'
		}, [
			E('span', { style: 'font-size: 13px;' }, 'ℹ️ ' + _('A Full-JSON profile is active, so DNS servers and routing rules are controlled directly by the profile JSON.')),
			E('a', { class: 'sb-touch-btn sb-touch-btn-primary', style: 'min-height: 36px; font-size: 12px; text-decoration: none; display: inline-flex; align-items: center;', href: L.url('admin/services/singbox/profiles') }, '📁 ' + _('Edit Profile JSON'))
		]) : E('span', { style: 'display:none;' });

		const dnsSettingsCard = E('div', { class: 'cbi-section sb-hero-card' }, [
			E('h3', { style: 'margin: 0 0 6px 0;' }, '🛡️ ' + _('Split-DNS & Upstream Resolvers')),
			E('p', { class: 'cbi-section-descr', style: 'margin: 0 0 12px 0;' }, _('Configure encrypted remote DoH/UDP resolver and domestic bypass DNS for link/YAML subscriptions.')),
			fullJsonBanner,
			E('div', { style: 'display: grid; grid-template-columns: repeat(auto-fit, minmax(210px, 1fr)); gap: 12px; align-items: end;' }, [
				E('div', { style: 'display: flex; flex-direction: column; gap: 6px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, _('Remote DNS (Proxied)')),
					remoteDnsInput
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 6px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, _('Direct DNS (Bypass)')),
					directDnsInput
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 6px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, _('DNS Resolution Strategy')),
					dnsStrategySelect
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 6px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, _('DNS Hijack')),
					dnsHijackSelect
				]),
				isFullProfile ? E('span', { style: 'display:none;' }) : saveDnsBtn
			]),
			dnsResultBox
		]);

		// 3. Maintenance & Cache Flush Card
		const cacheResultBox = E('div', { style: 'margin-top: 10px;' });
		const clearCacheBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn',
			style: 'min-height: 44px; font-size: 14px; background: rgba(59, 130, 246, 0.2); border: 1px solid rgba(59, 130, 246, 0.4); color: #60a5fa;',
			click: function() {
				clearCacheBtn.disabled = true;
				clearCacheBtn.textContent = _('Clearing DNS & Network Caches...');
				cacheResultBox.innerHTML = '';

				sb.clearCache().then(function(res) {
					clearCacheBtn.disabled = false;
					clearCacheBtn.innerHTML = '<span>🧹</span> ' + _('Clear Caches Now');
					if (res && res.success) {
						cacheResultBox.appendChild(E('div', {
							class: 'sb-stat-pill',
							style: 'border-left: 4px solid #10b981; color: #10b981; background: rgba(16, 185, 129, 0.1);'
						}, '✓ ' + _('Dnsmasq DNS cache, Sing-box cache, sockets & conntrack table flushed.')));
					} else {
						const errMsg = (res && res.error) ? res.error : _('Failed to clear caches.');
						cacheResultBox.appendChild(E('div', {
							class: 'sb-stat-pill',
							style: 'border-left: 4px solid #ef4444; color: #ef4444;'
						}, '✗ ' + errMsg));
						ui.addNotification(null, E('p', {}, errMsg));
					}
				}).catch(function(err) {
					clearCacheBtn.disabled = false;
					clearCacheBtn.innerHTML = '<span>🧹</span> ' + _('Clear Caches Now');
					ui.addNotification(null, E('p', {}, err.message || err));
				});
			}
		}, [
			E('span', { style: 'margin-right: 6px;' }, '🧹'),
			_('Clear Caches Now')
		]);

		const cacheCard = E('div', { class: 'cbi-section sb-hero-card' }, [
			E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 12px;' }, [
				E('div', {}, [
					E('h3', { style: 'margin: 0 0 4px 0;' }, '🧹 ' + _('Clear DNS & Socket Cache')),
					E('p', { class: 'cbi-section-descr', style: 'margin: 0;' }, _('Reset Dnsmasq cache, Sing-box internal DNS, QUIC/UDP source ports, and conntrack table.'))
				]),
				clearCacheBtn
			]),
			cacheResultBox
		]);

		// 4. Hardware Stats & Sing-box Binary / Panel Updater (Sub-tab 2)
		const coreVersionText = E('p', { class: 'sb-muted', style: 'margin: 4px 0 0 0; font-size: 13px;' }, inf.core_version || '-');
		const appVersionText = E('span', { class: 'sb-stat-value', style: 'color: #3b82f6;' }, inf.app_version || '1.0.5');
		const updateResultContainer = E('div', { style: 'margin-top: 15px;' });

		function runUpgradeFlow(kind, targetTag) {
			const isPanel = (kind === 'panel');
			const modalTitle = isPanel ? _('Updating LuCI Panel...') : _('Upgrading Sing-box Core...');
			const statusLine = E('p', { class: 'spinning' }, (isPanel ? _('Starting panel update to ') : _('Starting upgrade to ')) + targetTag + '...');
			ui.showModal(modalTitle, [statusLine]);

			function finishUpgrade(finalMsg) {
				ui.hideModal();
				if (isPanel) {
					ui.addNotification(null, E('p', {}, _('LuCI Panel updated successfully to: ') + finalMsg + ' — ' + _('Reloading page...')), 'info');
					appVersionText.textContent = String(finalMsg).replace(/^v/, '');
					updateResultContainer.innerHTML = '';
					updateResultContainer.appendChild(E('div', { class: 'sb-hero-card', style: 'border-left: 4px solid #10b981; color: #10b981; margin-top: 15px;' }, [
						E('h4', { style: 'margin: 0;' }, '✓ ' + _('LuCI Panel updated to ') + finalMsg),
						E('p', { class: 'sb-muted', style: 'margin: 6px 0 0 0;' }, _('Reloading LuCI interface...'))
					]));
					window.setTimeout(function() { window.location.reload(); }, 2500);
				} else {
					ui.addNotification(null, E('p', {}, _('Core upgraded successfully to: ') + finalMsg), 'info');
					sb.getCoreInfo().then(function(freshInf) {
						if (freshInf && freshInf.core_version) {
							coreVersionText.textContent = freshInf.core_version;
						}
					}).catch(function() {});
					updateResultContainer.innerHTML = '';
					updateResultContainer.appendChild(E('div', { class: 'sb-hero-card', style: 'border-left: 4px solid #10b981; color: #10b981; margin-top: 15px;' }, [
						E('h4', { style: 'margin: 0;' }, '✓ ' + _('Sing-box core updated to ') + finalMsg)
					]));
				}
			}

			let pollCount = 0;
			let errCount = 0;
			let idleCount = 0;
			let sawInstalling = false;
			const MAX_POLLS = 100;
			const MAX_ERRORS = 6;
			const MAX_IDLE = 4;

			function pollUpgradeProgress() {
				if (pollCount >= MAX_POLLS) {
					ui.hideModal();
					ui.addNotification(null, E('p', {}, _('Upgrade status polling timed out. Check router logs or refresh the page.')));
					return;
				}
				pollCount++;
				window.setTimeout(function() {
					sb.getUpgradeStatus().then(function(st) {
						errCount = 0;
						if (st && st.state === 'running') {
							idleCount = 0;
							if (st.step === 'installing') sawInstalling = true;
							const stepMap = isPanel ? {
								downloading: _('Downloading LuCI panel archive & SHA256SUMS (proxy / direct fallback)...'),
								verifying: _('Verifying SHA256 checksum & extracting package...'),
								installing: _('Installing new panel files while preserving your config...')
							} : {
								downloading: _('Downloading binary archive (using active proxy / mirror fallback)...'),
								verifying: _('Extracting archive & verifying config compatibility...'),
								restarting: _('Swapping binary & restarting Sing-box service...')
							};
							statusLine.textContent = stepMap[st.step] || _('Upgrading in background...');
							pollUpgradeProgress();
						} else if (st && st.state === 'done' && st.success) {
							finishUpgrade(st.new_version || targetTag);
						} else if (st && st.state === 'error') {
							ui.hideModal();
							ui.addNotification(null, E('p', {}, st.error || _('Upgrade failed.')));
						} else {
							idleCount++;
							if (idleCount >= MAX_IDLE) {
								ui.hideModal();
								ui.addNotification(null, E('p', {}, _('Upgrade worker did not report progress. Check router logs.')));
								return;
							}
							pollUpgradeProgress();
						}
					}).catch(function(err) {
						errCount++;
						if (isPanel && sawInstalling && errCount >= 3) {
							finishUpgrade(targetTag);
							return;
						}
						if (errCount >= MAX_ERRORS) {
							ui.hideModal();
							ui.addNotification(null, E('p', {}, _('Lost connection while checking upgrade status: ') + (err && err.message ? err.message : err)));
							return;
						}
						pollUpgradeProgress();
					});
				}, 1500);
			}

			const startPromise = isPanel ? sb.upgradePanel(targetTag) : sb.upgradeCore(targetTag);
			startPromise.then(function(upRes) {
				if (upRes && upRes.started) {
					pollUpgradeProgress();
				} else if (upRes && upRes.success) {
					finishUpgrade(upRes.new_version || targetTag);
				} else {
					ui.hideModal();
					ui.addNotification(null, E('p', {}, (upRes && upRes.error) ? upRes.error : _('Upgrade failed.')));
				}
			}).catch(function(err) {
				ui.hideModal();
				ui.addNotification(null, E('p', {}, err.message || err));
			});
		}

		const checkBtn = E('button', {
			class: 'sb-power-btn sb-power-start',
			style: 'min-height: 46px; font-size: 15px;',
			click: function() {
				checkBtn.disabled = true;
				checkBtn.textContent = _('Checking GitHub Releases...');
				updateResultContainer.innerHTML = '';

				sb.checkCoreUpdate().then(function(res) {
					checkBtn.disabled = false;
					checkBtn.innerHTML = '<span>🔍</span> ' + _('Check for Updates');

					if (!res || res.error) {
						updateResultContainer.appendChild(E('div', { class: 'sb-hero-card', style: 'border-left: 4px solid #ef4444; color: #ef4444; margin-top: 15px;' }, [
							E('p', { style: 'margin: 0;' }, (res && res.error) ? res.error : _('Failed to check for updates.'))
						]));
						return;
					}

					if (res.has_update) {
						const upgradeBtn = E('button', {
							type: 'button',
							class: 'sb-touch-btn sb-touch-btn-primary',
							style: 'min-height: 48px; font-size: 15px; margin-top: 12px;',
							click: function() {
								runUpgradeFlow('core', res.latest_version);
							}
						}, [
							E('span', { style: 'margin-right: 6px;' }, '🚀'),
							_('One-Tap Upgrade to ') + res.latest_version
						]);

						updateResultContainer.appendChild(E('div', { class: 'sb-hero-card', style: 'border-left: 4px solid #10b981; margin-top: 15px;' }, [
							E('h3', { style: 'margin: 0; color: #10b981;' }, '🌟 ' + _('New Update Available: ') + res.latest_version),
							E('p', { class: 'sb-muted', style: 'margin: 6px 0;' }, _('Current: ') + res.current_version + '  ➔  ' + _('Latest: ') + res.latest_version),
							upgradeBtn
						]));
					} else {
						updateResultContainer.appendChild(E('div', { class: 'sb-hero-card', style: 'border-left: 4px solid #3b82f6; color: #10b981; margin-top: 15px;' }, [
							E('h4', { style: 'margin: 0;' }, '✓ ' + _('Your Sing-box core is up to date!')),
							E('p', { class: 'sb-muted', style: 'margin: 4px 0 0 0;' }, _('Latest release: ') + res.latest_version + ' (' + _('Installed: ') + res.current_version + ')')
						]));
					}

					if (res.panel_latest_version && res.panel_latest_version !== 'Unknown') {
						if (res.panel_has_update) {
							const panelUpgradeBtn = E('button', {
								type: 'button',
								class: 'sb-touch-btn sb-touch-btn-primary',
								style: 'min-height: 46px; font-size: 14px;',
								click: function() {
									runUpgradeFlow('panel', res.panel_latest_version);
								}
							}, [
								E('span', { style: 'margin-right: 6px;' }, '🚀'),
								_('Update Panel to ') + res.panel_latest_version
							]);

							updateResultContainer.appendChild(E('div', { class: 'sb-hero-card', style: 'border-left: 4px solid #f59e0b; margin-top: 12px;' }, [
								E('h4', { style: 'margin: 0; color: #f59e0b;' }, '🔔 ' + _('LuCI Panel Update Available: ') + res.panel_latest_version),
								E('p', { class: 'sb-muted', style: 'margin: 6px 0 12px 0;' }, _('Installed: ') + (res.panel_current_version || '-') + '  ➔  ' + _('Latest: ') + res.panel_latest_version),
								E('div', { style: 'display: flex; flex-wrap: wrap; gap: 10px; align-items: center;' }, [
									panelUpgradeBtn,
									E('a', {
										href: res.panel_url || 'https://github.com/drostamani/Luci-app-Singbox/releases',
										target: '_blank',
										rel: 'noopener noreferrer',
										class: 'sb-touch-btn',
										style: 'min-height: 46px; font-size: 13px; text-decoration: none; display: inline-flex; align-items: center;'
									}, '↗ ' + _('Release Notes'))
								])
							]));
						} else {
							updateResultContainer.appendChild(E('div', { class: 'sb-hero-card', style: 'border-left: 4px solid #10b981; margin-top: 12px;' }, [
								E('p', { style: 'margin: 0; color: #10b981; font-weight: 600;' }, '✓ ' + _('LuCI Panel is up to date!')),
								E('p', { class: 'sb-muted', style: 'margin: 4px 0 0 0;' }, _('Installed: ') + (res.panel_current_version || '-') + ' (' + _('Latest: ') + res.panel_latest_version + ')')
							]));
						}
					}
				}).catch(function(err) {
					checkBtn.disabled = false;
					checkBtn.innerHTML = '<span>🔍</span> ' + _('Check for Updates');
					ui.addNotification(null, E('p', {}, err.message || err));
				});
			}
		}, [
			E('span', { style: 'margin-right: 6px;' }, '🔍'),
			_('Check for Updates')
		]);

		const ramText = (inf.mem_total_mb > 0)
			? ((inf.mem_avail_mb || 0) + ' / ' + inf.mem_total_mb + ' MB' + (inf.is_low_ram ? ' (Low-RAM)' : ''))
			: '-';
		const flashText = (inf.flash_free_mb > 0) ? (inf.flash_free_mb + ' MB') : '-';

		const hardwareGrid = E('div', { class: 'sb-stats-grid', style: 'margin-top: 0; margin-bottom: 16px;' }, [
			E('div', { class: 'sb-stat-pill' }, [
				E('span', { class: 'sb-stat-label' }, _('LuCI App Version')),
				appVersionText
			]),
			E('div', { class: 'sb-stat-pill' }, [
				E('span', { class: 'sb-stat-label' }, _('CPU Architecture')),
				E('span', { class: 'sb-stat-value' }, inf.arch || 'x86_64')
			]),
			E('div', { class: 'sb-stat-pill' }, [
				E('span', { class: 'sb-stat-label' }, _('Router RAM (Avail / Total)')),
				E('span', { class: 'sb-stat-value', style: inf.is_low_ram ? 'color: #f59e0b;' : 'color: #10b981;' }, ramText)
			]),
			E('div', { class: 'sb-stat-pill' }, [
				E('span', { class: 'sb-stat-label' }, _('Flash Free')),
				E('span', { class: 'sb-stat-value' }, flashText)
			]),
			E('div', { class: 'sb-stat-pill' }, [
				E('span', { class: 'sb-stat-label' }, _('OpenWrt Release')),
				E('span', { class: 'sb-stat-value' }, inf.os_release || 'OpenWrt 25.12')
			]),
			E('div', { class: 'sb-stat-pill' }, [
				E('span', { class: 'sb-stat-label' }, _('Core Status')),
				E('span', { class: 'sb-stat-value', style: (inf.clash_api_enabled === false) ? 'color: #f59e0b;' : 'color: #10b981;' }, (inf.clash_api_enabled === false) ? _('Installed (Tiny · No Clash API)') : _('Installed (Full · Clash API)'))
			])
		]);

		const binaryUpdateCard = E('div', { class: 'sb-hero-card' }, [
			E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 12px;' }, [
				E('div', {}, [
					E('h3', { style: 'margin: 0; font-size: 16px;' }, '📦 ' + _('Sing-box Binary Details')),
					coreVersionText
				]),
				checkBtn
			]),
			updateResultContainer
		]);

		const proxyEndpointPill = E('div', {
			class: 'sb-stat-pill',
			style: 'margin-bottom: 14px; border-inline-start: 4px solid var(--sb-accent-info);'
		});

		function renderProxyEndpoint(port, lanOn, user) {
			const host = lanOn ? (proxyCfg.lan_ip || window.location.hostname || '192.168.1.1') : '127.0.0.1';
			const authTag = (user && user.length > 0) ? ('🔒 ' + _('Auth: ') + user) : ('🔓 ' + _('No Auth'));
			proxyEndpointPill.replaceChildren(
				E('span', { class: 'sb-stat-label' }, _('Active Proxy Endpoints (SOCKS5 & HTTP)')),
				E('span', { class: 'sb-stat-value', style: 'font-family: monospace; font-size: 13px; direction: ltr; display: block; margin-top: 4px;' },
					'socks5://' + host + ':' + port + '  |  http://' + host + ':' + port + '  (' + authTag + ')')
			);
		}
		renderProxyEndpoint(proxyCfg.mixed_port || 2080, proxyCfg.mixed_lan_access !== false, proxyCfg.mixed_user || '');

		const proxyLanSelect = E('select', {
			class: 'cbi-input-select sb-large-input',
			style: 'width: 100%; font-size: 14px;'
		}, [
			E('option', { value: '1' }, '🌐 ' + _('Allow LAN Devices (0.0.0.0 / ::)')),
			E('option', { value: '0' }, '🔒 ' + _('Localhost Only (127.0.0.1)'))
		]);
		proxyLanSelect.value = (proxyCfg.mixed_lan_access === false) ? '0' : '1';

		const proxyPortInput = E('input', {
			type: 'number',
			min: '1',
			max: '65535',
			class: 'cbi-input-text sb-large-input',
			value: String(proxyCfg.mixed_port || 2080),
			style: 'width: 100%; box-sizing: border-box; font-family: monospace; font-size: 14px;'
		});

		const proxyUserInput = E('input', {
			type: 'text',
			class: 'cbi-input-text sb-large-input',
			placeholder: _('Leave empty for open LAN access'),
			value: proxyCfg.mixed_user || '',
			style: 'width: 100%; box-sizing: border-box; font-size: 14px;'
		});

		const proxyPassInput = E('input', {
			type: 'password',
			class: 'cbi-input-text sb-large-input',
			placeholder: _('Optional password'),
			value: proxyCfg.mixed_pass || '',
			style: 'width: 100%; box-sizing: border-box; font-size: 14px;'
		});

		const proxyResultBox = E('div', { style: 'margin-top: 12px;' });

		const saveProxyBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn sb-touch-btn-primary',
			style: 'min-height: 44px; font-size: 14px;',
			click: function() {
				const portVal = parseInt(proxyPortInput.value, 10) || 2080;
				const lanVal = (proxyLanSelect.value === '1');
				const userVal = proxyUserInput.value.trim();
				const passVal = proxyPassInput.value;
				if (portVal < 1 || portVal > 65535) {
					ui.addNotification(null, E('p', {}, _('Port must be between 1 and 65535.')));
					return;
				}
				saveProxyBtn.disabled = true;
				saveProxyBtn.textContent = _('Saving & Restarting Proxy...');
				proxyResultBox.innerHTML = '';

				sb.saveProxySettings(portVal, lanVal, userVal, passVal).then(function(res) {
					saveProxyBtn.disabled = false;
					saveProxyBtn.replaceChildren(
						E('span', { style: 'margin-inline-end: 6px;' }, '💾'),
						document.createTextNode(_('Save Proxy Settings'))
					);
					if (res && res.success) {
						renderProxyEndpoint(res.mixed_port || portVal, res.mixed_lan_access !== false, res.mixed_user || '');
						proxyResultBox.appendChild(E('div', {
							class: 'sb-stat-pill',
							style: 'border-inline-start: 4px solid var(--sb-accent-ok); color: var(--sb-accent-ok); background: rgba(16, 185, 129, 0.1);'
						}, '✓ ' + _('Local Mixed Proxy settings saved and verified.') + (res.restarted ? (' (' + _('Service Restarted') + ')') : '')));
					} else {
						const msg = (res && res.error) ? res.error : _('Failed to save proxy settings.');
						proxyResultBox.appendChild(E('div', {
							class: 'sb-stat-pill',
							style: 'border-inline-start: 4px solid var(--sb-accent-danger); color: var(--sb-accent-danger);'
						}, '✗ ' + msg));
						ui.addNotification(null, E('p', {}, msg));
					}
				}).catch(function(err) {
					saveProxyBtn.disabled = false;
					saveProxyBtn.replaceChildren(
						E('span', { style: 'margin-inline-end: 6px;' }, '💾'),
						document.createTextNode(_('Save Proxy Settings'))
					);
					ui.addNotification(null, E('p', {}, err.message || err));
				});
			}
		}, [
			E('span', { style: 'margin-inline-end: 6px;' }, '💾'),
			_('Save Proxy Settings')
		]);

		const proxySettingsCard = E('div', { class: 'cbi-section sb-hero-card' }, [
			E('h3', { style: 'margin: 0 0 6px 0;' }, '🔌 ' + _('Local Mixed Proxy (SOCKS5 / HTTP)')),
			E('p', { class: 'cbi-section-descr', style: 'margin: 0 0 12px 0;' }, _('Share this router\'s Sing-box tunnel directly as a SOCKS5/HTTP proxy for apps, Telegram, or browsers on your LAN.')),
			proxyEndpointPill,
			E('div', { style: 'display: grid; grid-template-columns: repeat(auto-fit, minmax(210px, 1fr)); gap: 12px; align-items: end;' }, [
				E('div', { style: 'display: flex; flex-direction: column; gap: 6px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, _('LAN Access')),
					proxyLanSelect
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 6px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, _('Mixed Listen Port')),
					proxyPortInput
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 6px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, _('Username (Optional)')),
					proxyUserInput
				]),
				E('div', { style: 'display: flex; flex-direction: column; gap: 6px;' }, [
					E('label', { class: 'sb-muted', style: 'font-size: 12px; font-weight: 600;' }, _('Password (Optional)')),
					proxyPassInput
				]),
				saveProxyBtn
			]),
			proxyResultBox
		]);

		const subTabs = sb.createSubTabs([
			{ id: 'runtime', label: '⚙️ ' + _('Core, IPv6 & DNS'), content: [coreSettingsCard, dnsSettingsCard, cacheCard] },
			{ id: 'proxy', label: '🔌 ' + _('Local Proxy'), content: [proxySettingsCard] },
			{ id: 'binary', label: '📦 ' + _('Core Binary & Hardware'), content: [hardwareGrid, binaryUpdateCard] }
		], 'runtime');

		return E('div', { class: 'cbi-map' }, [
			E('h2', {}, _('System, Core & Network Settings')),
			E('div', { class: 'cbi-map-descr' }, _('Manage proxy engine runtime settings, Split-DNS resolvers, hardware headroom, and Sing-box core updates.')),
			subTabs.root,
			sb.renderMobileDock('update')
		]);
	}
});
