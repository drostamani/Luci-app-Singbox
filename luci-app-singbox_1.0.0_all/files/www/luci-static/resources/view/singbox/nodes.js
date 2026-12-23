'use strict';
'require view';
'require ui';
'require singbox.common as sb';

return view.extend({
	load: function() {
		return Promise.all([
			sb.getNodes(),
			sb.getFeatures(),
			sb.getStatus()
		]);
	},

	render: function(data) {
		const nodes = data[0] || [];
		const features = data[1] || { current_node: 'auto' };
		const status = data[2] || {};
		let activeProtoFilter = 'ALL';

		function applyPingResult(card, badge, res) {
			if (!badge) return;
			if (res && res.delay > 0) {
				const d = Math.round(res.delay);
				badge.textContent = d + ' ms';
				badge.className = 'sb-ping-badge ' + (d < 160 ? 'sb-ping-fast' : (d < 320 ? 'sb-ping-medium' : 'sb-ping-slow'));
				if (card) card.dataset.delay = String(d);
			} else {
				badge.textContent = _('Timeout');
				badge.className = 'sb-ping-badge sb-ping-slow';
				if (card) card.dataset.delay = '999999';
			}
		}

		// Ping all button
		const pingAllBtn = E('button', {
			class: 'sb-power-btn sb-power-start',
			style: 'min-height: 44px; font-size: 14px;',
			click: function() {
				if (!nodes || nodes.length === 0) return;
				const pings = document.querySelectorAll('.sb-ping-badge');
				pings.forEach(function(el) { el.textContent = _('Testing...'); el.className = 'sb-ping-badge'; });

				pingAllBtn.disabled = true;
				const total = nodes.length;
				let done = 0;
				pingAllBtn.textContent = _('Testing 0/') + total + '...';
				const queue = nodes.map(function(n, i) { return { node: n, index: i }; });
				const CONCURRENCY = 4;
				let active = 0;

				function nextTask() {
					if (queue.length === 0) {
						if (active === 0) {
							pingAllBtn.disabled = false;
							pingAllBtn.replaceChildren(
								E('span', {}, '⚡'),
								document.createTextNode(' ' + _('Ping All Nodes'))
							);
						}
						return;
					}
					const item = queue.shift();
					active++;
					const el = document.getElementById('ping-tag-' + item.index);
					const cardEl = document.getElementById('node-card-' + item.index);
					sb.testLatency(item.node.tag, item.node.server, parseInt(item.node.server_port, 10) || 0).then(function(res) {
						applyPingResult(cardEl, el, res);
					}).catch(function() {
						applyPingResult(cardEl, el, null);
					}).then(function() {
						active--;
						done++;
						if (pingAllBtn.disabled) {
							pingAllBtn.textContent = _('Testing ') + done + '/' + total + '...';
						}
						nextTask();
					}, function() {
						active--;
						done++;
						nextTask();
					});
				}

				for (let w = 0; w < CONCURRENCY; w++) {
					nextTask();
				}
			}
		}, [
			E('span', {}, '⚡'),
			_('Ping All Nodes')
		]);

		const grid = E('div', { class: 'sb-nodes-grid' });

		const sortBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn sb-link',
			style: 'min-height: 44px; font-size: 13px; background: rgba(59, 130, 246, 0.18); border: 1px solid rgba(59, 130, 246, 0.35);',
			click: function() {
				const cards = Array.prototype.slice.call(grid.querySelectorAll('.sb-node-card'));
				cards.sort(function(a, b) {
					const da = Number(a.dataset.delay || '999999');
					const db = Number(b.dataset.delay || '999999');
					return da - db;
				});
				cards.forEach(function(c) { grid.appendChild(c); });
			}
		}, [
			E('span', { style: 'margin-inline-end: 4px;' }, '↕️'),
			_('Sort by Ping')
		]);

		function quickSelectSpecial(targetTag, label) {
			ui.showModal(_('Switching...'), [E('p', { class: 'spinning' }, _('Activating: ') + label)]);
			sb.selectNode(targetTag).then(function(res) {
				ui.hideModal();
				if (!res || res.success === false) {
					ui.addNotification(null, E('p', {}, (res && res.error) ? res.error : _('Failed to switch node.')));
					return;
				}
				grid.querySelectorAll('.sb-node-card').forEach(function(c) {
					c.classList.remove('sb-node-active');
					const b = c.querySelector('.sb-select-node-btn');
					if (b) { b.classList.remove('sb-touch-btn-primary'); b.textContent = _('Select'); }
				});
				ui.addNotification(null, E('p', {}, '✓ ' + _('Active node switched to: ') + (res.current_node || label)), 'info');
			}).catch(function(e) {
				ui.hideModal();
				ui.addNotification(null, E('p', {}, e.message || e));
			});
		}

		const autoModeBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn sb-touch-btn-secondary',
			style: 'min-height: 44px; font-size: 13px;',
			click: function() { quickSelectSpecial('auto', _('Auto (URL Test)')); }
		}, '⚡ ' + _('Auto'));

		const directModeBtn = E('button', {
			type: 'button',
			class: 'sb-touch-btn sb-touch-btn-secondary',
			style: 'min-height: 44px; font-size: 13px;',
			click: function() { quickSelectSpecial('direct', _('Direct')); }
		}, '➡️ ' + _('Direct'));

		// Quick Search / Filter Input
		const searchInput = E('input', {
			type: 'text',
			class: 'cbi-input-text sb-large-input',
			'aria-label': _('Filter nodes'),
			placeholder: _('🔍 Filter nodes by name, country, or protocol...'),
			style: 'max-width: 340px; font-size: 14px;'
		});

		function filterNodeCards() {
			const query = searchInput.value.toLowerCase().trim();
			const cards = grid.querySelectorAll('.sb-node-card');
			cards.forEach(function(card) {
				const text = (card.dataset.search || '').toLowerCase();
				const proto = (card.dataset.proto || '').toUpperCase();
				const matchQuery = (!query || text.indexOf(query) >= 0);
				const matchProto = (activeProtoFilter === 'ALL' || proto === activeProtoFilter);
				card.style.display = (matchQuery && matchProto) ? '' : 'none';
			});
		}

		searchInput.addEventListener('input', filterNodeCards);

		// Dynamic Protocol Filter Chips
		const protoSet = {};
		const protoList = ['ALL'];
		nodes.forEach(function(n) {
			const pt = (n && n.type) ? String(n.type).toUpperCase() : '';
			if (pt && !protoSet[pt]) {
				protoSet[pt] = true;
				protoList.push(pt);
			}
		});

		const protoFilterRow = E('div', { style: 'display: flex; flex-wrap: wrap; gap: 6px; margin-bottom: 12px; align-items: center;' });
		const protoBtns = {};
		protoList.forEach(function(pt) {
			const btn = E('button', {
				type: 'button',
				'aria-pressed': (pt === 'ALL') ? 'true' : 'false',
				class: 'sb-chip-toggle ' + (pt === 'ALL' ? 'sb-touch-btn-primary' : ''),
				style: 'padding: 5px 12px; font-size: 12px; border-radius: 9999px; cursor: pointer;',
				click: function() {
					activeProtoFilter = pt;
					Object.keys(protoBtns).forEach(function(k) {
						protoBtns[k].className = 'sb-chip-toggle ' + (k === pt ? 'sb-touch-btn-primary' : '');
						protoBtns[k].setAttribute('aria-pressed', (k === pt) ? 'true' : 'false');
					});
					filterNodeCards();
				}
			}, pt);
			protoBtns[pt] = btn;
			protoFilterRow.appendChild(btn);
		});

		if (!nodes || nodes.length === 0) {
			grid.appendChild(E('div', {
				class: 'sb-hero-card sb-muted',
				style: 'grid-column: 1 / -1; text-align: center; padding: 40px 20px;'
			}, [
				E('div', { style: 'font-size: 38px; margin-bottom: 10px;' }, '📥'),
				E('h3', { style: 'margin: 5px 0;' }, _('No Proxy Nodes Imported Yet')),
				E('p', { class: 'cbi-map-descr', style: 'margin: 6px 0 16px 0;' }, _('Please go to the Profiles tab and paste your subscription link to import your server locations.')),
				E('a', { class: 'sb-touch-btn sb-touch-btn-primary', href: L.url('admin/services/singbox/profiles') }, _('Go to Profiles'))
			]));
		} else {
			nodes.forEach(function(node, index) {
				const isCurrent = (node.tag === features.current_node) ||
					(status.active_node && status.active_node === node.tag && !status.resolved_node);
				const isAutoWinner = !isCurrent && (status.resolved_node && status.resolved_node === node.tag);
				const proto = (node.type || 'vless').toLowerCase();

				const pingBadge = E('span', {
					id: 'ping-tag-' + index,
					class: 'sb-ping-badge'
				}, '-');

				const testBtn = E('button', {
					type: 'button',
					class: 'sb-touch-btn',
					click: function() {
						const cardEl = document.getElementById('node-card-' + index);
						pingBadge.textContent = _('Testing...');
						pingBadge.className = 'sb-ping-badge';
						sb.testLatency(node.tag, node.server, parseInt(node.server_port, 10) || 0).then(function(res) {
							applyPingResult(cardEl, pingBadge, res);
						}).catch(function() {
							pingBadge.textContent = _('Error');
							pingBadge.className = 'sb-ping-badge sb-ping-slow';
							if (cardEl) cardEl.dataset.delay = '999999';
						});
					}
				}, _('Ping'));

				const selectBtn = E('button', {
					type: 'button',
					class: 'sb-touch-btn sb-select-node-btn ' + (isCurrent ? 'sb-touch-btn-primary' : ''),
					click: function() {
						ui.showModal(_('Switching...'), [E('p', { class: 'spinning' }, _('Activating node: ') + node.tag)]);
						sb.selectNode(node.tag).then(function(res) {
							ui.hideModal();
							if (!res || res.success === false) {
								ui.addNotification(null, E('p', {}, (res && res.error) ? res.error : _('Failed to switch node.')));
								return;
							}
							const activeTag = (res && res.current_node) ? res.current_node : node.tag;
							grid.querySelectorAll('.sb-node-card').forEach(function(c) {
								c.classList.remove('sb-node-active');
								c.classList.remove('sb-auto-winner');
								const wp = c.querySelector('.sb-winner-pill');
								if (wp) wp.style.display = 'none';
								const b = c.querySelector('.sb-select-node-btn');
								if (b) {
									b.classList.remove('sb-touch-btn-primary');
									b.textContent = _('Select');
								}
							});
							const curCard = document.getElementById('node-card-' + index);
							if (curCard) curCard.classList.add('sb-node-active');
							selectBtn.classList.add('sb-touch-btn-primary');
							selectBtn.textContent = _('✓ Active');
							ui.addNotification(null, E('p', {}, '✓ ' + _('Active node switched to: ') + activeTag), 'info');
						}).catch(function(e) {
							ui.hideModal();
							ui.addNotification(null, E('p', {}, e.message || e));
						});
					}
				}, isCurrent ? _('✓ Active') : _('Select'));

				let protoClass = 'sb-proto-vless';
				if (proto === 'hysteria2') protoClass = 'sb-proto-hysteria2';
				else if (proto === 'tuic') protoClass = 'sb-proto-tuic';
				else if (proto === 'trojan') protoClass = 'sb-proto-trojan';
				else if (proto === 'vmess') protoClass = 'sb-proto-vmess';
				else if (proto === 'shadowsocks') protoClass = 'sb-proto-ss';
				else if (proto === 'anytls') protoClass = 'sb-proto-hysteria2';

				const card = E('div', {
					id: 'node-card-' + index,
					'data-proto': proto.toUpperCase(),
					'data-delay': '999999',
					'data-search': [node.tag || '', node.server || '', proto].join(' '),
					class: 'sb-node-card' + (isCurrent ? ' sb-node-active' : '') + (isAutoWinner ? ' sb-auto-winner' : '')
				}, [
					E('div', { class: 'sb-node-header' }, [
						E('div', { class: 'sb-node-title' }, node.tag || '-'),
						E('div', { style: 'display: flex; align-items: center; gap: 5px; flex-shrink: 0;' }, [
							isAutoWinner ? E('span', { class: 'sb-badge-inline sb-winner-pill' }, '⚡ ' + _('Auto')) : E('span', { style: 'display:none;' }),
							E('span', { class: 'sb-proto-badge ' + protoClass }, proto.toUpperCase())
						])
					]),
					E('div', { class: 'sb-node-info' }, (node.server || '-') + ':' + (node.server_port || '-')),
					E('div', { class: 'sb-node-footer' }, [
						pingBadge,
						E('div', { style: 'display: flex; gap: 8px;' }, [
							testBtn,
							selectBtn
						])
					])
				]);

				grid.appendChild(card);
			});
		}

		// Mobile Floating Dock
		const mobileDock = sb.renderMobileDock('nodes');

		return E('div', { class: 'cbi-map' }, [
			E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 12px; margin-bottom: 12px;' }, [
				E('div', {}, [
					E('h2', { style: 'margin: 0;' }, _('Proxy Nodes') + ' (' + nodes.length + ')'),
					E('p', { class: 'cbi-map-descr', style: 'margin: 4px 0;' }, _('Search, filter by protocol, sort by latency, and select your optimal endpoint.'))
				]),
				E('div', { style: 'display: flex; gap: 8px; flex-wrap: wrap; align-items: center;' }, [
					searchInput,
					autoModeBtn,
					directModeBtn,
					sortBtn,
					pingAllBtn
				])
			]),
			protoFilterRow,
			grid,
			mobileDock
		]);
	}
});
