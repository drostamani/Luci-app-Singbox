'use strict';
'require view';
'require ui';
'require singbox.common as sb';

return view.extend({
	load: function() {
		return Promise.resolve({});
	},

	render: function() {
		// 1. Live Bandwidth & Speed Test Card
		const speedRouteSelect = E('select', {
			class: 'cbi-input-select sb-large-input',
			'aria-label': _('Speed test route'),
			style: 'max-width: 240px; font-size: 14px;'
		}, [
			E('option', { value: 'proxy' }, '🚀 ' + _('Proxy Tunnel (:2080)')),
			E('option', { value: 'direct' }, '🇮🇷 ' + _('Direct WAN'))
		]);

		const speedStreamsSelect = E('select', {
			class: 'cbi-input-select sb-large-input',
			'aria-label': _('Speed test streams'),
			style: 'max-width: 210px; font-size: 14px;'
		}, [
			E('option', { value: '4' }, '⚡ ' + _('4 Streams (Max Throughput)')),
			E('option', { value: '1' }, '1️⃣ ' + _('1 Stream (Single Flow)'))
		]);

		const speedTargetSelect = E('select', {
			class: 'cbi-input-select sb-large-input',
			'aria-label': _('Speed test target'),
			style: 'max-width: 230px; font-size: 14px;'
		}, [
			E('option', { value: 'cachefly' }, 'Cachefly Global CDN'),
			E('option', { value: 'google' }, 'Google Chrome CDN'),
			E('option', { value: 'ovh' }, 'OVH Europe')
		]);

		const speedResultBox = E('div', { style: 'margin-top: 14px;' });

		const runSpeedBtn = E('button', {
			class: 'sb-touch-btn sb-touch-btn-primary',
			style: 'min-height: 46px; font-size: 15px;',
			click: function() {
				const routeVal = speedRouteSelect.value;
				const streamsVal = parseInt(speedStreamsSelect.value, 10) || 4;
				const targetVal = speedTargetSelect.value;
				runSpeedBtn.disabled = true;
				runSpeedBtn.textContent = _('Running Download & Upload Test (~10s)...');
				speedResultBox.innerHTML = '';

				sb.runSpeedTest(routeVal, streamsVal, targetVal).then(function(res) {
					runSpeedBtn.disabled = false;
					runSpeedBtn.replaceChildren(
						E('span', { style: 'margin-inline-end: 6px;' }, '🚀'),
						document.createTextNode(_('Start Speed Test'))
					);
					if (!res || !res.success) {
						speedResultBox.appendChild(E('div', { class: 'sb-stat-pill', style: 'border-inline-start: 4px solid var(--sb-accent-danger); color: var(--sb-accent-danger);' }, [
							E('p', { style: 'margin: 0; font-weight: 600;' }, '❌ ' + ((res && res.error) ? res.error : _('Speed test failed or timed out.')))
						]));
						return;
					}
					const routeTag = (res.route_type === 'direct') ? ('🇮🇷 ' + _('Direct WAN')) : ('🚀 ' + _('Proxy Tunnel'));
					speedResultBox.appendChild(E('div', { class: 'sb-stats-grid', style: 'margin-top: 8px;' }, [
						E('div', { class: 'sb-stat-pill', style: 'border-inline-start: 4px solid var(--sb-accent-ok);' }, [
							E('span', { class: 'sb-stat-label' }, _('↓ Download Speed')),
							E('span', { class: 'sb-stat-value', style: 'color: var(--sb-accent-ok); font-size: 20px; font-weight: 700;' }, res.dl_mbps + ' Mbps')
						]),
						E('div', { class: 'sb-stat-pill', style: 'border-inline-start: 4px solid var(--sb-accent-info);' }, [
							E('span', { class: 'sb-stat-label' }, _('↑ Upload Speed')),
							E('span', { class: 'sb-stat-value', style: 'color: var(--sb-accent-info); font-size: 20px; font-weight: 700;' }, res.ul_mbps + ' Mbps')
						]),
						E('div', { class: 'sb-stat-pill' }, [
							E('span', { class: 'sb-stat-label' }, _('Transferred (DL / UL)')),
							E('span', { class: 'sb-stat-value' }, res.dl_mb + ' MB / ' + res.ul_mb + ' MB')
						]),
						E('div', { class: 'sb-stat-pill' }, [
							E('span', { class: 'sb-stat-label' }, _('Profile & Duration')),
							E('span', { class: 'sb-stat-value', style: 'font-size: 13px;' }, routeTag + ' · ' + res.streams + 'x (' + res.dl_sec + 's / ' + res.ul_sec + 's)')
						])
					]));
				}).catch(function(err) {
					runSpeedBtn.disabled = false;
					runSpeedBtn.replaceChildren(
						E('span', { style: 'margin-inline-end: 6px;' }, '🚀'),
						document.createTextNode(_('Start Speed Test'))
					);
					const msg = (err && err.message) ? err.message : String(err);
					speedResultBox.appendChild(E('div', { class: 'sb-stat-pill', style: 'border-inline-start: 4px solid var(--sb-accent-danger); color: var(--sb-accent-danger);' }, [
						E('p', { style: 'margin: 0; font-weight: 600;' }, '❌ ' + msg)
					]));
					ui.addNotification(null, E('p', {}, msg));
				});
			}
		}, [
			E('span', { style: 'margin-right: 6px;' }, '🚀'),
			_('Start Speed Test')
		]);

		const speedCard = E('div', { class: 'cbi-section sb-hero-card' }, [
			E('h3', { style: 'margin: 0 0 6px 0;' }, '🚀 ' + _('Router Live Speed Test (Download & Upload)')),
			E('p', { class: 'cbi-section-descr', style: 'margin: 0 0 12px 0;' }, _('Measure live tunnel throughput directly from router with zero SSH overhead (~10s burst). Note: consumes up to ~100 MB on metered connections.')),
			E('div', { class: 'sb-input-row', style: 'gap: 10px; flex-wrap: wrap;' }, [
				speedRouteSelect,
				speedStreamsSelect,
				speedTargetSelect,
				runSpeedBtn
			]),
			speedResultBox
		]);

		// 2. Host Reachability Card
		const pingTarget = E('input', {
			type: 'text',
			class: 'cbi-input-text sb-large-input',
			'aria-label': _('Target host or IP'),
			value: 'google.com',
			placeholder: 'google.com, youtube.com, 1.1.1.1:443',
			style: 'max-width: 340px; font-size: 14px;'
		});

		const pingOutput = E('div', {
			class: 'sb-terminal-box'
		}, _('Diagnostic output will appear here...'));

		const pingBtn = E('button', {
			class: 'sb-touch-btn sb-touch-btn-primary',
			style: 'min-height: 46px; font-size: 15px;',
			click: function() {
				const host = pingTarget.value.trim() || 'google.com';
				if (!sb.isValidHostInput(host, true)) {
					pingOutput.textContent = 'ERROR: ' + _('Invalid host or IP address.');
					return;
				}
				pingBtn.disabled = true;
				pingOutput.textContent = _('Testing reachability for ') + host + '...';

				sb.testLatency('ping', host, 0).then(function(res) {
					pingBtn.disabled = false;
					if (res && res.delay > 0) {
						const portLine = (res.port && res.port > 0) ? ('PORT: ' + res.port + ' (' + (res.method || 'TCP') + ')') : ('PROTOCOL: ' + (res.method || 'ICMP'));
						const routeLine = res.route ? ('ROUTE: ' + res.route + '\n') : '';
						const httpLine = (res.http_code && res.http_code !== '-') ? ('HTTP: ' + res.http_code + '\n') : '';
						pingOutput.textContent = 'HOST: ' + (res.host || host) + '\n' + portLine + '\n' + routeLine + httpLine + 'STATUS: REACHABLE\nLATENCY: ' + Math.round(res.delay) + ' ms';
					} else {
						pingOutput.textContent = 'HOST: ' + host + '\nSTATUS: UNREACHABLE / TIMEOUT';
					}
				}).catch(function(err) {
					pingBtn.disabled = false;
					pingOutput.textContent = 'ERROR: ' + (err.message || err);
				});
			}
		}, [
			E('span', { style: 'margin-right: 6px;' }, '📶'),
			_('Test Host Reachability')
		]);

		const pingCard = E('div', { class: 'cbi-section sb-hero-card' }, [
			E('h3', { style: 'margin: 0 0 6px 0;' }, '📶 ' + _('Host Reachability Test')),
			E('p', { class: 'cbi-section-descr', style: 'margin: 0 0 12px 0;' }, _('Verify HTTP/HTTPS connectivity and RTT through Sing-box Core or Direct WAN fallback.')),
			E('div', { class: 'sb-input-row' }, [
				pingTarget,
				pingBtn
			]),
			pingOutput
		]);

		// 3. Public Egress IPv4 / IPv6 Card (DNS & Egress Sub-tab)
		const egressResultBox = E('div', { style: 'margin-top: 12px;' }, [
			E('p', { class: 'sb-muted', style: 'margin: 0; font-size: 13px;' }, _('Click "Check Egress IPv4 / IPv6" to verify real Proxy Tunnel IPv4/IPv6 addresses, ISP/ASN, and Direct WAN IP directly from the router.'))
		]);

		function buildEgressCard(title, obj, accentColor, fallbackText) {
			const hasIp = obj && obj.ok && obj.ip;
			const subMeta = [];
			if (hasIp) {
				if (obj.country) subMeta.push(obj.country + (obj.city ? (', ' + obj.city) : ''));
				if (obj.org || obj.asn) subMeta.push([obj.asn, obj.org].filter(Boolean).join(' · '));
			}
			return E('div', {
				class: 'sb-stat-pill',
				style: 'border-left: 4px solid ' + (hasIp ? accentColor : '#64748b') + ';'
			}, [
				E('span', { class: 'sb-stat-label' }, title),
				E('span', {
					class: 'sb-stat-value',
					style: 'font-family: monospace; word-break: break-all; color: ' + (hasIp ? accentColor : 'var(--sb-text-muted)') + ';'
				}, hasIp ? obj.ip : fallbackText),
				E('span', { class: 'sb-muted', style: 'font-size: 12px; margin-top: 4px;' }, hasIp ? (subMeta.join(' | ') || _('Geo lookup unavailable')) : '-')
			]);
		}

		const runEgressBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn sb-touch-btn-primary',
			style: 'min-height: 44px; font-size: 14px;',
			click: function() {
				runEgressBtn.disabled = true;
				runEgressBtn.textContent = _('Probing Proxy IPv4 / IPv6 & WAN...');
				sb.getEgressInfo().then(function(res) {
					runEgressBtn.disabled = false;
					runEgressBtn.innerHTML = '<span>🌍</span> ' + _('Check Egress IPv4 / IPv6');
					egressResultBox.innerHTML = '';
					if (!res || !res.success) {
						egressResultBox.appendChild(E('div', { class: 'sb-stat-pill', style: 'border-left: 4px solid #ef4444; color: #ef4444;' }, _('Failed to probe egress IP addresses.')));
						return;
					}
					if (!res.running) {
						egressResultBox.appendChild(E('div', { class: 'sb-stat-pill', style: 'border-left: 4px solid #f59e0b; color: #f59e0b; margin-bottom: 10px;' }, _('Sing-box core is stopped — only Direct WAN can be probed.')));
					} else if (res.active_node) {
						egressResultBox.appendChild(E('div', { class: 'sb-muted', style: 'font-size: 12px; margin-bottom: 8px;' }, _('Active Outbound: ') + String(res.active_node)));
					}
					egressResultBox.appendChild(E('div', { class: 'sb-egress-grid' }, [
						buildEgressCard(_('🚀 Proxy Exit IPv4'), res.proxy_v4, '#10b981', res.running ? _('Unavailable / Timeout') : _('Core Stopped')),
						buildEgressCard(_('🌍 Proxy Exit IPv6'), res.proxy_v6, '#3b82f6', res.running ? _('Not Available (IPv4-Only Node)') : _('Core Stopped')),
						buildEgressCard(_('🇮🇷 Direct WAN IPv4'), res.direct_v4, '#f59e0b', _('Unreachable'))
					]));
				}).catch(function(err) {
					runEgressBtn.disabled = false;
					runEgressBtn.innerHTML = '<span>🌍</span> ' + _('Check Egress IPv4 / IPv6');
					egressResultBox.innerHTML = '';
					egressResultBox.appendChild(E('div', { class: 'sb-stat-pill', style: 'border-left: 4px solid #ef4444; color: #ef4444;' }, err.message || String(err)));
				});
			}
		}, [
			E('span', { style: 'margin-right: 6px;' }, '🌍'),
			_('Check Egress IPv4 / IPv6')
		]);

		const egressCard = E('div', { class: 'cbi-section sb-hero-card' }, [
			E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 10px;' }, [
				E('div', {}, [
					E('h3', { style: 'margin: 0 0 4px 0;' }, '🌍 ' + _('Live Public IP & Egress Check')),
					E('p', { class: 'cbi-section-descr', style: 'margin: 0;' }, _('Inspect active Proxy IPv4, Proxy IPv6 (Dual-Stack verification), ASN/Country, and Direct WAN IP.'))
				]),
				runEgressBtn
			]),
			egressResultBox
		]);

		// 4. DNS Resolution & Anti-Leak Test Card
		const dnsTargetInput = E('input', {
			type: 'text',
			class: 'cbi-input-text sb-large-input',
			'aria-label': _('Domain to resolve'),
			value: 'google.com',
			placeholder: _('Domain e.g. google.com, varzesh3.com'),
			style: 'max-width: 320px; font-size: 14px;'
		});

		const dnsServerSelect = E('select', {
			class: 'cbi-input-select sb-large-input',
			'aria-label': _('DNS resolver server'),
			style: 'max-width: 320px; font-size: 14px;'
		}, [
			E('option', { value: 'singbox' }, _('Sing-box Split-DNS (127.0.0.1:6450) [Recommended]')),
			E('option', { value: 'dnsmasq' }, _('Router Dnsmasq (127.0.0.1:53)')),
			E('option', { value: 'wan' }, _('Direct WAN Gateway (Domestic ISP)'))
		]);

		const dnsResultBox = E('div', { style: 'margin-top: 14px;' });

		const runDnsTestBtn = E('button', {
			class: 'sb-touch-btn sb-touch-btn-primary',
			style: 'min-height: 46px; font-size: 15px;',
			click: function() {
				const domain = dnsTargetInput.value.trim() || 'google.com';
				if (!sb.isValidHostInput(domain, false)) {
					dnsResultBox.innerHTML = '';
					dnsResultBox.appendChild(E('div', { class: 'sb-stat-pill', style: 'border-left: 4px solid #ef4444; color: #ef4444;' }, [
						E('p', { style: 'margin: 0; font-weight: 600;' }, _('Invalid domain or IP address.'))
					]));
					return;
				}
				const srvType = dnsServerSelect.value;
				runDnsTestBtn.disabled = true;
				runDnsTestBtn.textContent = _('Resolving DNS...');
				dnsResultBox.innerHTML = '';

				sb.testDns(domain, srvType).then(function(res) {
					runDnsTestBtn.disabled = false;
					runDnsTestBtn.innerHTML = '<span>🔍</span> ' + _('Test DNS Resolution');

					if (!res || !res.success) {
						dnsResultBox.appendChild(E('div', { class: 'sb-stat-pill', style: 'border-left: 4px solid #ef4444; color: #ef4444;' }, [
							E('p', { style: 'margin: 0; font-weight: 600;' }, _('DNS Resolution Failed / Timed Out')),
							E('p', { class: 'sb-muted', style: 'margin: 4px 0 0 0; font-size: 12px;' }, res ? (res.raw || res.error || _('No IP returned')) : _('Query failed'))
						]));
						return;
					}

					let routeBadgeColor = '#3b82f6';
					let routeLabel = '🌍 ' + _('Proxied via Sing-box Remote DoH');
					if (res.route_type === 'direct') {
						routeBadgeColor = '#10b981';
						routeLabel = '🇮🇷 ' + _('Direct WAN (Domestic Iran Bypass)');
					} else if (res.route_type === 'adblock') {
						routeBadgeColor = '#a855f7';
						routeLabel = '🛡️ ' + _('Blocked by Ad Filter');
					}

					let latencyColor = '#10b981';
					if (res.latency > 300) latencyColor = '#ef4444';
					else if (res.latency > 100) latencyColor = '#f59e0b';

					const ipPills = (res.ips || []).map(function(ip) {
						return E('span', {
							class: 'sb-stat-pill',
							style: 'display: inline-block; padding: 4px 10px; margin: 3px; font-family: monospace; font-size: 13px; color: #38bdf8; background: rgba(56, 189, 248, 0.1); border: 1px solid rgba(56, 189, 248, 0.3);'
						}, ip);
					});

					dnsResultBox.appendChild(E('div', { class: 'sb-stats-grid', style: 'margin-top: 10px;' }, [
						E('div', { class: 'sb-stat-pill', style: 'grid-column: 1 / -1; background: var(--sb-pill-bg); border-left: 5px solid ' + routeBadgeColor + ';' }, [
							E('span', { class: 'sb-stat-label', style: 'font-size: 12px;' }, _('DNS Routing Classification')),
							E('span', { class: 'sb-stat-value', style: 'color: ' + routeBadgeColor + '; font-size: 18px; font-weight: 700;' }, routeLabel)
						]),
						E('div', { class: 'sb-stat-pill' }, [
							E('span', { class: 'sb-stat-label' }, _('Tested Domain')),
							E('span', { class: 'sb-stat-value' }, res.domain)
						]),
						E('div', { class: 'sb-stat-pill' }, [
							E('span', { class: 'sb-stat-label' }, _('Query Latency')),
							E('span', { class: 'sb-stat-value', style: 'color: ' + latencyColor + ';' }, res.latency + ' ms')
						]),
						E('div', { class: 'sb-stat-pill', style: 'grid-column: 1 / -1;' }, [
							E('span', { class: 'sb-stat-label' }, _('Resolver Server')),
							E('span', { class: 'sb-stat-value', style: 'font-size: 13px;' }, res.server)
						]),
						E('div', { class: 'sb-stat-pill', style: 'grid-column: 1 / -1;' }, [
							E('span', { class: 'sb-stat-label', style: 'margin-bottom: 6px;' }, _('Resolved IP Addresses (' + (res.ips ? res.ips.length : 0) + ')')),
							E('div', { style: 'display: flex; flex-wrap: wrap;' }, ipPills.length > 0 ? ipPills : [E('span', { class: 'sb-muted' }, _('None'))])
						])
					]));
				}).catch(function(err) {
					runDnsTestBtn.disabled = false;
					runDnsTestBtn.innerHTML = '<span>🔍</span> ' + _('Test DNS Resolution');
					const msg = (err && err.message) ? err.message : String(err || _('RPC request failed'));
					dnsResultBox.innerHTML = '';
					dnsResultBox.appendChild(E('div', { class: 'sb-stat-pill', style: 'border-left: 4px solid #ef4444; color: #ef4444;' }, [
						E('p', { style: 'margin: 0; font-weight: 600;' }, _('DNS Test Request Failed')),
						E('p', { class: 'sb-muted', style: 'margin: 4px 0 0 0; font-size: 12px;' }, msg + ' — ' + _('If you recently upgraded or restarted rpcd, please refresh and sign in again.'))
					]));
					ui.addNotification(null, E('p', {}, msg));
				});
			}
		}, [
			E('span', { style: 'margin-right: 6px;' }, '🔍'),
			_('Test DNS Resolution')
		]);

		const makePresetBtn = function(label, domain) {
			return E('button', {
				type: 'button',
				class: 'sb-chip-toggle',
				style: 'padding: 6px 12px; font-size: 13px;',
				click: function() {
					dnsTargetInput.value = domain;
					runDnsTestBtn.click();
				}
			}, label);
		};

		const presetRow = E('div', { style: 'display: flex; flex-wrap: wrap; gap: 8px; margin-bottom: 12px;' }, [
			makePresetBtn('🌐 Google', 'google.com'),
			makePresetBtn('📺 YouTube', 'youtube.com'),
			makePresetBtn('🇮🇷 Varzesh3', 'varzesh3.com'),
			makePresetBtn('🛍️ Digikala', 'digikala.com'),
			makePresetBtn('🛡️ AdBlock Test', 'adservice.google.com')
		]);

		const dnsCard = E('div', { class: 'cbi-section sb-hero-card' }, [
			E('h3', { style: 'margin: 0 0 6px 0;' }, '🔍 ' + _('DNS Resolution & Anti-Leak Test')),
			E('p', { class: 'cbi-section-descr', style: 'margin: 0 0 12px 0;' }, _('Test domain resolution against Sing-box Split-DNS or router Dnsmasq to verify bypass and ad filtering.')),
			presetRow,
			E('div', { class: 'sb-input-row', style: 'gap: 10px; flex-wrap: wrap;' }, [
				dnsTargetInput,
				dnsServerSelect,
				runDnsTestBtn
			]),
			dnsResultBox
		]);

		// 5. STUN NAT Type Test Card (NAT / STUN Sub-tab)
		const natRouteSelect = E('select', {
			class: 'cbi-input-select sb-large-input',
			'aria-label': _('STUN route'),
			style: 'max-width: 260px; font-size: 14px;'
		}, [
			E('option', { value: 'proxy' }, '🚀 ' + _('Proxy Tunnel (Egress IP)')),
			E('option', { value: 'direct' }, '🇮🇷 ' + _('Direct WAN (Iran Local IP)'))
		]);

		const stunServerSelect = E('select', {
			class: 'cbi-input-select sb-large-input',
			'aria-label': _('STUN server'),
			style: 'max-width: 380px; font-size: 14px;'
		}, [
			E('option', { value: 'stun.miwifi.com:3478' }, 'Xiaomi Global (Full Cone RFC 3489 - Fast)'),
			E('option', { value: 'stun.voipgate.com:3478' }, 'VoIPGate EU (Full Cone RFC 3489 - Low Latency)'),
			E('option', { value: 'stun.cloudflare.com:3478' }, 'Cloudflare (RFC 5389 - External IP Only)')
		]);

		const natResultBox = E('div', { style: 'margin-top: 14px;' });

		const runNatBtn = E('button', {
			class: 'sb-touch-btn sb-touch-btn-primary',
			style: 'min-height: 46px; font-size: 15px;',
			click: function() {
				const server = stunServerSelect.value;
				if (!sb.isValidHostInput(server, true)) {
					natResultBox.innerHTML = '';
					natResultBox.appendChild(E('div', { class: 'sb-stat-pill', style: 'border-left: 4px solid #ef4444; color: #ef4444;' }, [
						E('p', { style: 'margin: 0; font-weight: 600;' }, _('Invalid STUN server address.'))
					]));
					return;
				}
				const routeType = natRouteSelect.value;
				runNatBtn.disabled = true;
				runNatBtn.textContent = _('Testing STUN / NAT Type...');
				natResultBox.innerHTML = '';

				sb.testNat(server, routeType).then(function(res) {
					runNatBtn.disabled = false;
					runNatBtn.innerHTML = '<span>⚡</span> ' + _('Test NAT Type');

					if (!res || !res.success) {
						natResultBox.appendChild(E('div', { class: 'sb-stat-pill', style: 'border-left: 4px solid #ef4444; color: #ef4444;' }, [
							E('p', { style: 'margin: 0; font-weight: 600;' }, '❌ ' + ((res && res.error) ? res.error : _('NAT Test failed. Direct UDP traffic might be blocked by ISP.')))
						]));
						return;
					}

					let natBadgeColor = '#10b981';
					if (res.not_supported || res.nat_type.indexOf('RFC 5389') >= 0) {
						natBadgeColor = '#3b82f6';
					} else if (res.nat_type.indexOf('NAT 4') >= 0 || res.nat_type.indexOf('Symmetric') >= 0) {
						natBadgeColor = '#ef4444';
					} else if (res.nat_type.indexOf('NAT 3') >= 0 || res.nat_type.indexOf('NAT 2') >= 0) {
						natBadgeColor = '#f59e0b';
					}

					const routeBadgeText = (res.route_type === 'direct') ? '🇮🇷 Direct WAN' : '🚀 Proxy Tunnel';
					const routeBadgeColor = (res.route_type === 'direct') ? '#f59e0b' : '#10b981';
					const routeBg = (res.route_type === 'direct') ? 'rgba(245, 158, 11, 0.15)' : 'rgba(16, 185, 129, 0.15)';

					natResultBox.appendChild(E('div', { class: 'sb-stats-grid', style: 'margin-top: 10px;' }, [
						E('div', { class: 'sb-stat-pill', style: 'grid-column: 1 / -1; background: var(--sb-pill-bg); border-left: 5px solid ' + natBadgeColor + ';' }, [
							E('div', { style: 'display: flex; justify-content: space-between; align-items: center; margin-bottom: 4px;' }, [
								E('span', { class: 'sb-stat-label', style: 'font-size: 12px;' }, _('Detected NAT Type (Gaming / P2P)')),
								E('span', { style: 'font-size: 12px; font-weight: 600; padding: 2px 8px; border-radius: 4px; background: ' + routeBg + '; color: ' + routeBadgeColor + ';' }, routeBadgeText)
							]),
							E('span', { class: 'sb-stat-value', style: 'color: ' + natBadgeColor + '; font-size: 20px; font-weight: 700;' }, '🎮 ' + res.nat_type)
						]),
						E('div', { class: 'sb-stat-pill' }, [
							E('span', { class: 'sb-stat-label' }, _('External Address')),
							E('span', { class: 'sb-stat-value', style: 'color: #3b82f6;' }, res.external_address || '-')
						]),
						E('div', { class: 'sb-stat-pill' }, [
							E('span', { class: 'sb-stat-label' }, _('STUN Latency')),
							E('span', { class: 'sb-stat-value' }, res.latency || '-')
						]),
						E('div', { class: 'sb-stat-pill' }, [
							E('span', { class: 'sb-stat-label' }, _('NAT Mapping')),
							E('span', { class: 'sb-stat-value' }, res.mapping || '-')
						]),
						E('div', { class: 'sb-stat-pill' }, [
							E('span', { class: 'sb-stat-label' }, _('NAT Filtering')),
							E('span', { class: 'sb-stat-value' }, res.filtering || '-')
						])
					]));

					if (res.not_supported) {
						natResultBox.appendChild(E('div', { class: 'sb-stat-pill', style: 'margin-top: 10px; border-left: 4px solid #3b82f6; font-size: 13px;' }, [
							E('span', { style: 'font-weight: 600;' }, 'ℹ️ ' + _('Note: ')),
							_('This server supports RFC 5389 Binding only (External IP & Port discovery). To test NAT 1-4 behavior (Full Cone vs Symmetric for Gaming), select Xiaomi Global or VoIPGate.')
						]));
					}
				}).catch(function(err) {
					runNatBtn.disabled = false;
					runNatBtn.innerHTML = '<span>⚡</span> ' + _('Test NAT Type');
					const msg = (err && err.message) ? err.message : String(err || _('RPC request failed'));
					natResultBox.innerHTML = '';
					natResultBox.appendChild(E('div', { class: 'sb-stat-pill', style: 'border-left: 4px solid #ef4444; color: #ef4444;' }, [
						E('p', { style: 'margin: 0; font-weight: 600;' }, _('NAT Test Request Failed')),
						E('p', { class: 'sb-muted', style: 'margin: 4px 0 0 0; font-size: 12px;' }, msg + ' — ' + _('If you recently upgraded or restarted rpcd, please refresh and sign in again.'))
					]));
					ui.addNotification(null, E('p', {}, msg));
				});
			}
		}, [
			E('span', { style: 'margin-right: 6px;' }, '⚡'),
			_('Test NAT Type')
		]);

		const natCard = E('div', { class: 'cbi-section sb-hero-card' }, [
			E('h3', { style: 'margin: 0 0 6px 0;' }, '🎮 ' + _('STUN NAT Type Test (Gaming & P2P)')),
			E('p', { class: 'cbi-section-descr', style: 'margin: 0 0 12px 0;' }, _('Detect NAT mapping & filtering behavior (Full Cone NAT 1 is optimal for online gaming and VoIP).')),
			E('div', { class: 'sb-input-row', style: 'gap: 10px; flex-wrap: wrap;' }, [
				natRouteSelect,
				stunServerSelect,
				runNatBtn
			]),
			natResultBox
		]);

		const subTabs = sb.createSubTabs([
			{ id: 'speed', label: '🚀 ' + _('Speed & Reachability'), content: [speedCard, pingCard] },
			{ id: 'dns', label: '🔍 ' + _('DNS & Egress IP'), content: [egressCard, dnsCard] },
			{ id: 'nat', label: '🎮 ' + _('NAT / STUN'), content: [natCard] }
		], 'speed');

		return E('div', { class: 'cbi-map' }, [
			E('h2', {}, _('Network Diagnostics & Tools')),
			E('div', { class: 'cbi-map-descr' }, _('Run live router throughput tests, check real IPv4/IPv6 exit endpoints, test Split-DNS rules, and probe UDP NAT type.')),
			subTabs.root,
			sb.renderMobileDock('tools')
		]);
	}
});
