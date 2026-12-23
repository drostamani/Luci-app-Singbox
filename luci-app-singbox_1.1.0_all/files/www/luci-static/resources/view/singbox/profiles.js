'use strict';
'require view';
'require ui';
'require singbox.common as sb';

return view.extend({
	load: function() {
		return Promise.all([
			sb.getProfiles(),
			sb.getNodes()
		]);
	},

	render: function(data) {
		let profiles = data[0] || [];
		let nodes = data[1] || [];
		const profilesContainer = E('div', { class: 'sb-profiles-list', style: 'display: flex; flex-direction: column; gap: 14px;' });

		function reloadProfilesList() {
			return Promise.all([sb.getProfiles(), sb.getNodes()]).then(function(fresh) {
				renderProfilesList(fresh[0] || [], fresh[1] || []);
			}).catch(function(err) {
				ui.addNotification(null, E('p', {}, (err && err.message) ? err.message : _('Failed to refresh profiles.')));
			});
		}

		function routeLabel(routeVal) {
			if (routeVal === 'proxy') return '🚀 PROXY';
			if (routeVal === 'direct') return '🇮🇷 DIRECT';
			return '⚡ AUTO';
		}

		function buildRouteSelect(defaultVal, includePerProfile, customStyle) {
			const opts = [];
			if (includePerProfile) {
				opts.push(E('option', { value: '' }, _('Profile Default')));
			}
			opts.push(E('option', { value: 'auto' }, '⚡ ' + _('Auto (Proxy / Direct)')));
			opts.push(E('option', { value: 'proxy' }, '🚀 ' + _('Proxy')));
			opts.push(E('option', { value: 'direct' }, '🇮🇷 ' + _('Direct')));

			const sel = E('select', {
				class: 'cbi-input-select sb-large-input',
				style: customStyle || 'min-height: 40px; font-size: 13px; padding: 6px 10px;'
			}, opts);
			sel.value = defaultVal || (includePerProfile ? '' : 'auto');
			return sel;
		}

		function formatPrettyText(rawText, prettyJson) {
			if (!rawText) return '';
			if (!prettyJson) return rawText;
			try {
				return JSON.stringify(JSON.parse(rawText), null, 2);
			} catch (e) {
				return rawText;
			}
		}

		function showViewContentModal(prof) {
			ui.showModal(_('Loading Profile Content...'), [
				E('p', { class: 'spinning' }, _('Reading saved profile content from router...'))
			]);

			sb.getProfileContent(prof.id).then(function(res) {
				ui.hideModal();
				if (!res || !res.success) {
					ui.addNotification(null, E('p', {}, (res && res.error) ? res.error : _('Could not load profile content')));
					return;
				}

				let rawText = res.raw_content || '';
				const activeText = res.active_config || '';
				let activeTab = rawText ? 'raw' : 'active';
				let prettyEnabled = true;
				let isEditing = false;

				const metaPill = E('div', {
					class: 'sb-meta-pill'
				});

				const codePre = E('pre', {
					class: 'sb-code-pre'
				});

				const codeEditor = E('textarea', {
					class: 'sb-code-pre sb-code-editor',
					spellcheck: 'false',
					style: 'display: none;'
				});

				const editErrorBanner = E('div', {
					class: 'sb-stat-pill',
					style: 'display: none; border-left: 4px solid #ef4444; color: #ef4444; margin-bottom: 10px; font-size: 12px;'
				});

				const rawTabBtn = E('button', {
					type: 'button',
					class: 'sb-touch-btn sb-touch-btn-primary',
					style: 'min-height: 36px; font-size: 12px; padding: 6px 12px;'
				}, '📄 ' + _('Profile Content'));

				const activeTabBtn = E('button', {
					type: 'button',
					class: 'sb-touch-btn',
					style: 'min-height: 36px; font-size: 12px; padding: 6px 12px;'
				}, '⚙️ ' + _('Active Router JSON'));

				const prettyToggleBtn = E('button', {
					type: 'button',
					class: 'sb-touch-btn',
					style: 'min-height: 36px; font-size: 12px; padding: 6px 12px;'
				}, '✨ ' + _('Pretty JSON: ON'));

				const editModeBtn = E('button', {
					type: 'button',
					class: 'sb-touch-btn',
					style: 'min-height: 36px; font-size: 12px; padding: 6px 12px; background: rgba(245, 158, 11, 0.16); border: 1px solid rgba(245, 158, 11, 0.35); color: #f59e0b;'
				}, '✏️ ' + _('Edit Raw'));

				function currentDisplayedText() {
					if (isEditing && activeTab === 'raw') {
						return codeEditor.value;
					}
					const src = (activeTab === 'raw') ? rawText : activeText;
					if (!src) {
						return (activeTab === 'raw')
							? _('(No saved raw content yet for this profile. Click "Edit Raw" to paste content or "Update Now" to fetch.)')
							: _('(Active router config not generated yet.)');
					}
					return formatPrettyText(src, prettyEnabled);
				}

				const saveEditBtn = E('button', {
					type: 'button',
					class: 'sb-touch-btn sb-touch-btn-primary',
					style: 'min-height: 38px; font-size: 13px; display: none;',
					click: function() {
						const newContent = codeEditor.value || '';
						if (!newContent.trim()) {
							editErrorBanner.textContent = _('Profile content cannot be empty.');
							editErrorBanner.style.display = 'block';
							return;
						}
						saveEditBtn.disabled = true;
						saveEditBtn.textContent = _('Validating & Applying...');
						editErrorBanner.style.display = 'none';

						sb.saveProfileContent(prof.id, newContent).then(function(sres) {
							saveEditBtn.disabled = false;
							saveEditBtn.textContent = '💾 ' + _('Save & Apply');
							if (sres && sres.success) {
								rawText = newContent;
								isEditing = false;
								ui.hideModal();
								const msg = sres.tunnel_restarted
									? _('Profile validated & applied! Nodes: ') + (sres.count || 0) + _(' · DNS cache reset & tunnel restarted')
									: _('Profile validated & saved! Nodes: ') + (sres.count || 0);
								ui.addNotification(null, E('p', {}, '✓ ' + msg), 'info');
								reloadProfilesList();
							} else {
								editErrorBanner.textContent = (sres && sres.error) ? sres.error : _('Validation failed.');
								editErrorBanner.style.display = 'block';
							}
						}).catch(function(err) {
							saveEditBtn.disabled = false;
							saveEditBtn.textContent = '💾 ' + _('Save & Apply');
							editErrorBanner.textContent = err.message || String(err);
							editErrorBanner.style.display = 'block';
						});
					}
				}, '💾 ' + _('Save & Apply'));

				function renderContent() {
					const src = (activeTab === 'raw') ? rawText : activeText;
					const displayed = (activeTab === 'raw' && !rawText)
						? _('(No saved raw content yet for this profile. Click "Edit Raw" to paste content or "Update Now" to fetch.)')
						: ((activeTab === 'active' && !activeText) ? _('(Active router config not generated yet.)') : formatPrettyText(src, prettyEnabled));

					codePre.textContent = displayed;
					codePre.style.display = (isEditing && activeTab === 'raw') ? 'none' : 'block';
					codeEditor.style.display = (isEditing && activeTab === 'raw') ? 'block' : 'none';
					saveEditBtn.style.display = (isEditing && activeTab === 'raw') ? 'inline-flex' : 'none';
					editModeBtn.style.display = (activeTab === 'raw') ? 'inline-flex' : 'none';
					editModeBtn.textContent = isEditing ? ('👁️ ' + _('Preview')) : ('✏️ ' + _('Edit Raw'));
					if (!isEditing) editErrorBanner.style.display = 'none';

					const lines = displayed ? displayed.split('\n').length : 0;
					const bytes = src ? src.length : 0;
					const sizeStr = (bytes >= 1024) ? ((bytes / 1024).toFixed(1) + ' KB') : (bytes + ' B');
					metaPill.replaceChildren(
						E('span', {}, activeTab === 'raw' ? _('Profile Raw Content') : _('Adapted Active Config (/tmp/singbox/config.json)')),
						E('span', {}, _('Size: ') + sizeStr + ' · ' + _('Lines: ') + lines + ' · ' + _('Route: ') + routeLabel(res.update_route))
					);

					rawTabBtn.className = 'sb-touch-btn ' + (activeTab === 'raw' ? 'sb-touch-btn-primary' : '');
					activeTabBtn.className = 'sb-touch-btn ' + (activeTab === 'active' ? 'sb-touch-btn-primary' : '');
					prettyToggleBtn.textContent = prettyEnabled ? ('✨ ' + _('Pretty JSON: ON')) : ('📝 ' + _('Pretty JSON: OFF'));
				}

				rawTabBtn.addEventListener('click', function() { activeTab = 'raw'; renderContent(); });
				activeTabBtn.addEventListener('click', function() { isEditing = false; activeTab = 'active'; renderContent(); });
				prettyToggleBtn.addEventListener('click', function() {
					prettyEnabled = !prettyEnabled;
					if (isEditing && activeTab === 'raw') {
						codeEditor.value = formatPrettyText(codeEditor.value, prettyEnabled);
					}
					renderContent();
				});
				editModeBtn.addEventListener('click', function() {
					if (!isEditing) {
						activeTab = 'raw';
						codeEditor.value = rawText ? formatPrettyText(rawText, prettyEnabled) : '';
						isEditing = true;
					} else {
						isEditing = false;
					}
					renderContent();
				});

				const copyBtn = E('button', {
					type: 'button',
					class: 'sb-touch-btn',
					style: 'min-height: 38px; font-size: 13px; background: rgba(16, 185, 129, 0.16); border: 1px solid rgba(16, 185, 129, 0.35); color: #34d399;',
					click: function() {
						const txt = currentDisplayedText();
						if (navigator.clipboard && navigator.clipboard.writeText) {
							navigator.clipboard.writeText(txt).then(function() {
								ui.addNotification(null, E('p', {}, _('Content copied to clipboard.')), 'info');
							}).catch(function() {
								ui.addNotification(null, E('p', {}, _('Clipboard permission denied by browser.')));
							});
						} else {
							const ta = document.createElement('textarea');
							ta.value = txt;
							document.body.appendChild(ta);
							ta.select();
							try {
								document.execCommand('copy');
								ui.addNotification(null, E('p', {}, _('Content copied to clipboard.')), 'info');
							} catch (e) {
								ui.addNotification(null, E('p', {}, _('Copy failed.')));
							}
							document.body.removeChild(ta);
						}
					}
				}, '📋 ' + _('Copy'));

				const downloadBtn = E('button', {
					type: 'button',
					class: 'sb-touch-btn',
					style: 'min-height: 38px; font-size: 13px; background: rgba(59, 130, 246, 0.16); border: 1px solid rgba(59, 130, 246, 0.35); color: #60a5fa;',
					click: function() {
						const txt = currentDisplayedText();
						const ext = (res.format === 'json' || activeTab === 'active') ? '.json' : '.txt';
						const fname = (prof.name || prof.id || 'profile').replace(/[^a-zA-Z0-9._-]+/g, '_') + (activeTab === 'active' ? '_config' : '') + ext;
						const mime = (ext === '.json') ? 'application/json;charset=utf-8' : 'text/plain;charset=utf-8';
						const blob = new Blob([txt], { type: mime });
						const url = URL.createObjectURL(blob);
						const a = document.createElement('a');
						a.href = url;
						a.download = fname;
						document.body.appendChild(a);
						a.click();
						document.body.removeChild(a);
						URL.revokeObjectURL(url);
					}
				}, '⬇️ ' + _('Download'));

				renderContent();

				ui.showModal('👁️ ' + _('Profile Content: ') + (prof.name || prof.id), [
					E('div', { style: 'display: flex; gap: 8px; flex-wrap: wrap; margin-bottom: 10px;' }, [
						rawTabBtn,
						activeTabBtn,
						prettyToggleBtn,
						editModeBtn
					]),
					metaPill,
					editErrorBanner,
					codePre,
					codeEditor,
					E('div', { class: 'right', style: 'margin-top: 14px; display: flex; justify-content: flex-end; gap: 8px; flex-wrap: wrap;' }, [
						saveEditBtn,
						copyBtn,
						downloadBtn,
						E('button', {
							type: 'button',
							class: 'cbi-button cbi-button-neutral',
							click: ui.hideModal
						}, _('Close'))
					])
				]);
			}).catch(function(err) {
				ui.hideModal();
				ui.addNotification(null, E('p', {}, err.message || err));
			});
		}

		// Add Profile Modal trigger
		function showAddModal(existingProf) {
			const nameInput = E('input', {
				type: 'text',
				class: 'cbi-input-text sb-large-input',
				placeholder: _('e.g. Primary Subscription'),
				value: existingProf ? existingProf.name : ''
			});

			const urlInput = E('input', {
				type: 'text',
				class: 'cbi-input-text sb-large-input',
				placeholder: _('https://... or vless:// / hysteria2:// link'),
				value: existingProf ? existingProf.url : ''
			});

			const modalRouteSelect = buildRouteSelect(
				existingProf ? (existingProf.update_route || 'auto') : 'auto',
				false,
				'width: 100%; min-height: 42px; font-size: 14px;'
			);

			const modalAutoSelect = E('select', {
				class: 'cbi-input-select sb-large-input',
				style: 'width: 100%; min-height: 42px; font-size: 14px;'
			}, [
				E('option', { value: '1' }, '🟢 ' + _('Enabled (Background Cron)')),
				E('option', { value: '0' }, '⚪ ' + _('Disabled (Manual Only)'))
			]);
			modalAutoSelect.value = (existingProf && existingProf.auto_update === false) ? '0' : '1';

			const modalIntervalSelect = E('select', {
				class: 'cbi-input-select sb-large-input',
				style: 'width: 100%; min-height: 42px; font-size: 14px;'
			}, [
				E('option', { value: '1' }, _('Every 1 Hour')),
				E('option', { value: '3' }, _('Every 3 Hours')),
				E('option', { value: '6' }, _('Every 6 Hours')),
				E('option', { value: '12' }, _('Every 12 Hours')),
				E('option', { value: '24' }, _('Every 24 Hours')),
				E('option', { value: '48' }, _('Every 48 Hours')),
				E('option', { value: '72' }, _('Every 72 Hours'))
			]);
			modalIntervalSelect.value = String((existingProf && existingProf.interval) ? existingProf.interval : '12');

			ui.showModal(existingProf ? _('Edit Profile') : _('➕ Add Subscription Profile'), [
				E('div', { class: 'cbi-value', style: 'margin-bottom: 12px;' }, [
					E('label', { class: 'cbi-value-title', style: 'font-weight: 600; margin-bottom: 4px; display: block;' }, _('Profile Name')),
					E('div', { class: 'cbi-value-field' }, [nameInput])
				]),
				E('div', { class: 'cbi-value', style: 'margin-bottom: 12px;' }, [
					E('label', { class: 'cbi-value-title', style: 'font-weight: 600; margin-bottom: 4px; display: block;' }, _('Subscription Link / Share URL')),
					E('div', { class: 'cbi-value-field' }, [urlInput])
				]),
				E('div', { class: 'cbi-value', style: 'margin-bottom: 12px;' }, [
					E('label', { class: 'cbi-value-title', style: 'font-weight: 600; margin-bottom: 4px; display: block;' }, _('Update Outbound Route')),
					E('div', { class: 'cbi-value-field' }, [modalRouteSelect])
				]),
				E('div', { style: 'display: grid; grid-template-columns: repeat(auto-fit, minmax(170px, 1fr)); gap: 10px; margin-bottom: 12px;' }, [
					E('div', { class: 'cbi-value' }, [
						E('label', { class: 'cbi-value-title', style: 'font-weight: 600; margin-bottom: 4px; display: block;' }, _('Auto Update')),
						E('div', { class: 'cbi-value-field' }, [modalAutoSelect])
					]),
					E('div', { class: 'cbi-value' }, [
						E('label', { class: 'cbi-value-title', style: 'font-weight: 600; margin-bottom: 4px; display: block;' }, _('Interval')),
						E('div', { class: 'cbi-value-field' }, [modalIntervalSelect])
					])
				]),
				E('div', { class: 'right', style: 'margin-top: 18px; display: flex; justify-content: flex-end; gap: 8px;' }, [
					E('button', {
						class: 'cbi-button cbi-button-neutral',
						click: ui.hideModal
					}, _('Cancel')),
					E('button', {
						class: 'sb-touch-btn sb-touch-btn-primary',
						click: function() {
							const name = nameInput.value.trim() || 'Subscription ' + (profiles.length + 1);
							const url = urlInput.value.trim();
							const routeMode = modalRouteSelect.value || 'auto';
							const autoEnabled = (modalAutoSelect.value === '1');
							const ivHours = modalIntervalSelect.value || '12';
							if (!url) {
								ui.addNotification(null, E('p', {}, _('Please paste a valid subscription URL.')));
								return;
							}
							ui.showModal(_('Saving & Fetching...'), [E('p', { class: 'spinning' }, _('Fetching nodes via ') + routeLabel(routeMode) + '...')]);
							sb.saveProfile(name, url, existingProf ? existingProf.id : '', routeMode, autoEnabled, ivHours).then(function(res) {
								ui.hideModal();
								if (res && res.success) {
									const via = res.route_used ? (' (' + res.route_used.toUpperCase() + ')') : '';
									const resetNote = res.tunnel_restarted ? _(' · DNS cache reset & tunnel restarted') : _(' · DNS cache reset');
									ui.addNotification(null, E('p', {}, _('Profile saved') + via + _('! Nodes: ') + (res.count || 0) + resetNote), 'info');
									reloadProfilesList();
								} else {
									ui.addNotification(null, E('p', {}, (res && res.error) ? res.error : _('Failed to update subscription')));
								}
							}).catch(function(err) {
								ui.hideModal();
								ui.addNotification(null, E('p', {}, err.message || err));
							});
						}
					}, _('Save & Import'))
				])
			]);
		}

		// Update All Route Override & Button
		const globalRouteSelect = buildRouteSelect('', true, 'min-height: 44px; font-size: 13px; max-width: 190px;');

		const updateAllBtn = E('button', {
			class: 'sb-touch-btn sb-touch-btn-primary',
			style: 'min-height: 44px; font-size: 14px;',
			click: function() {
				if (!profiles || profiles.length === 0) {
					ui.addNotification(null, E('p', {}, _('No profiles saved yet. Add a subscription first.')));
					return;
				}
				const routeOverride = globalRouteSelect.value || '';
				ui.showModal(_('Updating All Subscriptions...'), [E('p', { class: 'spinning' }, _('Refreshing all saved profiles and reloading Sing-box...'))]);
				sb.updateAllSubs(routeOverride).then(function(res) {
					ui.hideModal();
					if (res && res.success) {
						ui.addNotification(null, E('p', {}, _('Updated ') + (res.updated || 1) + '/' + (res.total_profiles || 1) + _(' profiles! Total nodes: ') + (res.count || 0) + _(' · DNS cache reset & tunnel restarted')), 'info');
						reloadProfilesList();
					} else {
						ui.addNotification(null, E('p', {}, (res && res.error) ? res.error : _('Failed to update subscriptions')));
					}
				}).catch(function(err) {
					ui.hideModal();
					ui.addNotification(null, E('p', {}, err.message || err));
				});
			}
		}, [
			E('span', { style: 'margin-right: 4px;' }, '🔄'),
			_('Update All')
		]);

		// Add Profile Button
		const addBtn = E('button', {
			class: 'sb-power-btn sb-power-start',
			style: 'min-height: 44px; font-size: 14px;',
			click: function() { showAddModal(); }
		}, [
			E('span', {}, '➕'),
			_('Add Profile')
		]);

		function renderProfilesList(curProfiles, curNodes) {
			profiles = curProfiles || [];
			nodes = curNodes || [];
			profilesContainer.innerHTML = '';

			if (!profiles || profiles.length === 0) {
			// Quick Import card for first-time setup
			const quickUrlInput = E('input', {
				type: 'text',
				class: 'cbi-input-text sb-large-input',
				placeholder: _('Paste subscription link (https://... or vless://, hysteria2://, clash yaml)...'),
				style: 'flex: 1;'
			});

			const quickImportBtn = E('button', {
				class: 'sb-touch-btn sb-touch-btn-primary',
				style: 'min-height: 46px; font-size: 14px;',
				click: function() {
					const url = quickUrlInput.value.trim();
					if (!url) {
						ui.addNotification(null, E('p', {}, _('Please paste a valid subscription URL.')));
						return;
					}
					ui.showModal(_('Importing...'), [E('p', { class: 'spinning' }, _('Fetching nodes from subscription...'))]);
					sb.saveProfile('Default Subscription', url).then(function(res) {
						ui.hideModal();
						if (res && res.success) {
							const resetNote = res.tunnel_restarted ? _(' · DNS cache reset & tunnel restarted') : '';
							ui.addNotification(null, E('p', {}, _('Profile added! Total nodes: ') + (res.count || 0) + resetNote), 'info');
							reloadProfilesList();
						} else {
							ui.addNotification(null, E('p', {}, (res && res.error) ? res.error : _('Import failed')));
						}
					}).catch(function(err) {
						ui.hideModal();
						ui.addNotification(null, E('p', {}, err.message || err));
					});
				}
			}, [
				E('span', { style: 'margin-right: 6px;' }, '⚡'),
				_('Import & Save')
			]);

			profilesContainer.appendChild(E('div', { class: 'sb-hero-card', style: 'text-align: center; padding: 35px 20px;' }, [
				E('div', { style: 'font-size: 38px; margin-bottom: 8px;' }, '📁'),
				E('h3', { style: 'margin: 4px 0;' }, _('No Subscription Profiles Yet')),
				E('p', { class: 'cbi-map-descr', style: 'margin: 6px 0 16px 0;' }, _('Add your subscription link below to import all your nodes into Sing-box:')),
				E('div', { class: 'sb-input-row', style: 'max-width: 650px; margin: 0 auto;' }, [
					quickUrlInput,
					quickImportBtn
				])
			]));
		} else {
			profiles.forEach(function(prof) {
				const updateBtn = E('button', {
					class: 'sb-touch-btn sb-touch-btn-primary',
					style: 'min-height: 38px; font-size: 13px;',
					click: function() {
						if (!prof.url || !prof.url.trim()) {
							ui.addNotification(null, E('p', {}, _('No URL saved for this profile. Please paste the subscription link.')));
							showAddModal(prof);
							return;
						}
						const chosenRoute = prof.update_route || 'auto';
						ui.showModal(_('Updating Profile...'), [E('p', { class: 'spinning' }, _('Refreshing ') + prof.name + ' (' + routeLabel(chosenRoute) + ')...')]);
						sb.updateSub(prof.url, prof.id, chosenRoute).then(function(res) {
							ui.hideModal();
							if (res && res.success) {
								const via = res.route_used ? (' [' + res.route_used.toUpperCase() + ']') : '';
								const resetNote = res.tunnel_restarted ? _(' · DNS cache reset & tunnel restarted') : _(' · DNS cache reset');
								ui.addNotification(null, E('p', {}, _('Updated ') + prof.name + via + _('! Nodes: ') + res.count + resetNote), 'info');
								reloadProfilesList();
							} else {
								ui.addNotification(null, E('p', {}, (res && res.error) ? res.error : _('Update failed')));
							}
						}).catch(function(err) {
							ui.hideModal();
							ui.addNotification(null, E('p', {}, err.message || err));
						});
					}
				}, [
					E('span', { style: 'margin-right: 4px;' }, '🔄'),
					_('Update')
				]);

				const viewContentBtn = E('button', {
					class: 'sb-touch-btn',
					style: 'min-height: 38px; font-size: 13px; background: rgba(16, 185, 129, 0.16); border: 1px solid rgba(16, 185, 129, 0.35); color: #34d399;',
					click: function() { showViewContentModal(prof); }
				}, [
					E('span', { style: 'margin-right: 4px;' }, '👁️'),
					_('View')
				]);

				const editBtn = E('button', {
					class: 'sb-touch-btn',
					style: 'min-height: 38px; font-size: 13px; background: rgba(59, 130, 246, 0.18); border: 1px solid rgba(59, 130, 246, 0.35); color: #60a5fa;',
					click: function() { showAddModal(prof); }
				}, [
					E('span', { style: 'margin-right: 4px;' }, '✏️'),
					_('Edit')
				]);

				const deleteBtn = E('button', {
					class: 'sb-touch-btn sb-power-stop',
					style: 'min-height: 38px; font-size: 13px;',
					click: function() {
						ui.showModal(_('Delete Profile?'), [
							E('p', {}, _('Are you sure you want to delete profile: ') + (prof.name || prof.id) + '?'),
							E('div', { class: 'right', style: 'display: flex; justify-content: flex-end; gap: 8px; margin-top: 16px;' }, [
								E('button', { type: 'button', class: 'cbi-button cbi-button-neutral', click: ui.hideModal }, _('Cancel')),
								E('button', {
									type: 'button',
									class: 'sb-touch-btn sb-power-stop',
									click: function() {
										ui.showModal(_('Deleting Profile...'), [E('p', { class: 'spinning' }, _('Removing profile and updating Sing-box...'))]);
										sb.deleteProfile(prof.id || prof.name).then(function(res) {
											ui.hideModal();
											if (res && res.success) {
												ui.addNotification(null, E('p', {}, _('Deleted profile: ') + prof.name), 'info');
												reloadProfilesList();
											} else {
												ui.addNotification(null, E('p', {}, (res && res.error) ? res.error : _('Failed to delete profile')));
											}
										}).catch(function(err) {
											ui.hideModal();
											ui.addNotification(null, E('p', {}, err.message || err));
										});
									}
								}, _('Delete'))
							])
						]);
					}
				}, [
					E('span', { style: 'margin-right: 4px;' }, '🗑️'),
					_('Delete')
				]);

				const activateBtn = E('button', {
					class: 'sb-touch-btn',
					style: prof.active
						? 'min-height: 40px; font-size: 13px; background: rgba(16, 185, 129, 0.22); border: 1px solid rgba(16, 185, 129, 0.45); color: #10b981; font-weight: 700;'
						: 'min-height: 40px; font-size: 13px; background: rgba(245, 158, 11, 0.16); border: 1px solid rgba(245, 158, 11, 0.35); color: #fbbf24;',
					disabled: prof.active === true,
					click: function() {
						if (prof.active) return;
						ui.showModal(_('Activating Profile...'), [E('p', { class: 'spinning' }, _('Switching Sing-box to ') + prof.name + '...')]);
						sb.activateProfile(prof.id).then(function(res) {
							ui.hideModal();
							if (res && res.success) {
								ui.addNotification(null, E('p', {}, _('Activated ') + prof.name + _('! Nodes: ') + (res.count || 0)), 'info');
								reloadProfilesList();
							} else {
								ui.addNotification(null, E('p', {}, (res && res.error) ? res.error : _('Failed to activate profile')));
							}
						}).catch(function(err) {
							ui.hideModal();
							ui.addNotification(null, E('p', {}, err.message || err));
						});
					}
				}, prof.active ? ('✅ ' + _('Active')) : ('⚡ ' + _('Set Active')));

				const card = E('div', { class: 'sb-hero-card', style: prof.active ? 'border-left: 4px solid #10b981;' : '' }, [
					E('div', { style: 'display: flex; justify-content: space-between; align-items: flex-start; flex-wrap: wrap; gap: 10px; margin-bottom: 12px;' }, [
						E('div', {}, [
							E('h3', { style: 'margin: 0; font-size: 17px; font-weight: 700;' }, '📁 ' + prof.name),
							E('p', { class: 'sb-muted', style: 'margin: 4px 0 0 0; font-size: 12px; word-break: break-all;' }, prof.url || _('No subscription URL saved'))
						]),
						E('div', { class: 'sb-card-actions' }, [
							activateBtn,
							updateBtn,
							viewContentBtn,
							editBtn,
							deleteBtn
						])
					]),
					E('div', { class: 'sb-stats-grid' }, [
						E('div', { class: 'sb-stat-pill' }, [
							E('span', { class: 'sb-stat-label' }, _('Nodes Count')),
							E('span', { class: 'sb-stat-value', style: 'color: #10b981;' }, String(prof.node_count || (prof.active ? nodes.length : 0) || 0))
						]),
						E('div', { class: 'sb-stat-pill' }, [
							E('span', { class: 'sb-stat-label' }, _('Last Updated')),
							E('span', { class: 'sb-stat-value' }, prof.last_update || '-')
						]),
						E('div', { class: 'sb-stat-pill' }, [
							E('span', { class: 'sb-stat-label' }, _('Update Route')),
							E('span', { class: 'sb-stat-value', style: 'color: #60a5fa;' }, routeLabel(prof.update_route || 'auto'))
						]),
						E('div', { class: 'sb-stat-pill' }, [
							E('span', { class: 'sb-stat-label' }, _('Auto Update')),
							E('span', { class: 'sb-stat-value', style: 'color: #3b82f6;' }, prof.auto_update ? (_('Every ') + (prof.interval || '12') + 'h') : _('Disabled'))
						])
					])
				]);

				profilesContainer.appendChild(card);
			});
		}
		}

		renderProfilesList(profiles, nodes);

		// Mobile Floating Dock
		const mobileDock = sb.renderMobileDock('profiles');

		return E('div', { class: 'cbi-map' }, [
			E('div', { style: 'display: flex; justify-content: space-between; align-items: center; flex-wrap: wrap; gap: 12px; margin-bottom: 14px;' }, [
				E('div', {}, [
					E('h2', { style: 'margin: 0;' }, _('Profiles & Subscriptions')),
					E('p', { class: 'cbi-map-descr', style: 'margin: 4px 0;' }, _('Add and manage multiple subscription profiles and automatic refresh schedules.'))
				]),
				E('div', { style: 'display: flex; gap: 8px; flex-wrap: wrap; align-items: center;' }, [
					globalRouteSelect,
					updateAllBtn,
					addBtn
				])
			]),
			profilesContainer,
			mobileDock
		]);
	}
});
