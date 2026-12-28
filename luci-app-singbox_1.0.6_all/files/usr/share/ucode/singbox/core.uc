import * as uci from 'uci';
import * as ubus from 'ubus';
import * as util from 'singbox.util';
import * as parser from 'singbox.parser';
import * as gen from 'singbox.gen';

function uci_get_main_all() {
	try {
		let cur = uci.cursor();
		if (cur) {
			let m = cur.get_all('singbox', 'main');
			if (type(m) === 'object') return m;
		}
	} catch (e) {}
	return {};
}

function uci_get_opt(sec, opt, def_val) {
	try {
		let cur = uci.cursor();
		if (cur) {
			let v = cur.get('singbox', sec, opt);
			if (v !== null && length('' + v) > 0) return '' + v;
		}
	} catch (e) {}
	return (def_val !== null) ? def_val : '';
}

function uci_get_port(sec, opt, def_val) {
	let v = trim(uci_get_opt(sec, opt, def_val));
	return util.is_safe_port(v) ? v : def_val;
}

function get_clash_runtime_meta() {
	let clash_port = uci_get_port('main', 'clash_api_port', '9090');
	let secret = '';
	let selector_tag = 'proxy';
	let conf = util.read_json('/tmp/singbox/config.json');
	if (type(conf) === 'object') {
		if (type(conf.experimental) === 'object' && type(conf.experimental.clash_api) === 'object') {
			if (conf.experimental.clash_api.secret) {
				secret = '' + conf.experimental.clash_api.secret;
			}
		}
		if (type(conf.outbounds) === 'array') {
			let first_sel = '';
			for (let ob in conf.outbounds) {
				if (ob && ob.type === 'selector' && ob.tag) {
					if (ob.tag === 'proxy') {
						first_sel = 'proxy';
						break;
					}
					if (length(first_sel) === 0) first_sel = '' + ob.tag;
				}
			}
			if (length(first_sel) > 0) selector_tag = first_sel;
		}
	}
	return { port: clash_port, secret: secret, selector_tag: selector_tag };
}

function clash_auth_flag(secret) {
	if (!secret || length(secret) === 0) return ' ';
	return " -H 'Authorization: Bearer " + util.sh_escape(secret) + "' ";
}

function semver_gt(a, b) {
	let sa = replace('' + (a || ''), /^v/, '');
	let sb = replace('' + (b || ''), /^v/, '');
	let ma = match(sa, /([0-9]+)\.([0-9]+)\.([0-9]+)/);
	let mb = match(sb, /([0-9]+)\.([0-9]+)\.([0-9]+)/);
	if (!ma || !mb) return (length(sa) > 0 && sa !== sb);
	for (let i = 1; i <= 3; i++) {
		let na = int(ma[i] || '0');
		let nb = int(mb[i] || '0');
		if (na > nb) return true;
		if (na < nb) return false;
	}
	return false;
}

function detect_core_capabilities() {
	let bin_path = '/usr/bin/sing-box';
	let sig = util.file_sig(bin_path);
	let cache_path = '/tmp/singbox/core_caps.json';
	if (length(sig) > 0) {
		let cached = util.read_json(cache_path);
		if (type(cached) === 'object' && cached.sig === sig && type(cached.clash_api) === 'boolean') {
			return cached;
		}
	}

	let ver_raw = util.exec_cmd(bin_path + ' version 2>/dev/null') || '';
	let version = '';
	let tags = '';
	for (let line in split(ver_raw, '\n')) {
		let tl = trim(line);
		if (length(version) === 0 && index(tl, 'sing-box version') === 0) {
			let mv = match(tl, /([0-9]+\.[0-9]+\.[0-9]+)/);
			if (mv && mv[1]) version = mv[1];
		} else if (index(tl, 'Tags:') === 0) {
			tags = trim(substr(tl, 5));
		}
	}

	let has_tags_line = length(tags) > 0;
	let clash_api = has_tags_line ? (match(tags, /(^|,|\s)with_clash_api(,|\s|$)/) !== null) : true;
	let variant = (has_tags_line && !clash_api) ? 'tiny' : 'full';
	let caps = {
		sig: sig,
		version: version,
		tags: tags,
		clash_api: clash_api,
		variant: variant
	};
	if (length(sig) > 0) {
		util.exec_cmd('mkdir -p /tmp/singbox');
		util.write_json(cache_path, caps);
	}
	return caps;
}

function now_ms() {
	let raw = util.read_file('/proc/uptime');
	if (raw) {
		let sec_tok = split(trim(raw), /\s+/)[0];
		if (sec_tok) {
			let dp = split(sec_tok, '.');
			let sec = int(dp[0] || '0');
			let cs = length(dp) > 1 ? int(substr(dp[1] + '00', 0, 2)) : 0;
			return sec * 1000 + cs * 10;
		}
	}
	return int(time()) * 1000;
}

function url_encode(str) {
	let s = '' + (str || '');
	let enc = '';
	for (let i = 0; i < length(s); i++) {
		let c = substr(s, i, 1);
		if (match(c, /^[a-zA-Z0-9_\.\-\~]$/)) {
			enc += c;
		} else {
			enc += sprintf('%%%02X', ord(c));
		}
	}
	return enc;
}

function flush_network_caches() {
	util.exec_cmd('killall -HUP dnsmasq 2>/dev/null || /etc/init.d/dnsmasq restart 2>/dev/null');
	let meta = get_clash_runtime_meta();
	let auth = clash_auth_flag(meta.secret);
	util.exec_cmd('curl -s --connect-timeout 2' + auth + '-X DELETE http://127.0.0.1:' + meta.port + '/connections 2>/dev/null; curl -s --connect-timeout 2' + auth + '-X POST http://127.0.0.1:' + meta.port + '/dns/flush 2>/dev/null');
	util.exec_cmd('ip route flush cache 2>/dev/null; conntrack -F 2>/dev/null');
}

export function get_service_status() {
	let pid_str = '';
	let running = false;
	try {
		let ub = ubus.connect();
		if (ub) {
			let svc = ub.call('service', 'list', { name: 'singbox' });
			ub.disconnect();
			let inst = (svc && svc.singbox && svc.singbox.instances) ? svc.singbox.instances.singbox : null;
			if (inst && inst.running === true && inst.pid) {
				running = true;
				pid_str = '' + inst.pid;
			}
		}
	} catch (e) {}

	if (!running) {
		pid_str = trim(util.exec_cmd("pgrep -f '/tmp/singbox/config.json'"));
		running = length(pid_str) > 0;
	}

	let memory = 0;
	let uptime = 0;
	let connections_count = 0;
	let active_node = '';
	let resolved_node = '';
	let traffic = { up: 0, down: 0 };
	let m = uci_get_main_all();
	let cur_mode = trim('' + (m.mode || '')) || 'tproxy';
	let cur_ipv6 = ('' + (m.ipv6_proxy || '0')) === '1';
	let cur_disable_fakeip = ('' + (m.disable_fakeip || '1')) !== '0';
	let caps = detect_core_capabilities();
	let stats_source = 'none';

	if (running) {
		let pids = split(pid_str, '\n');
		let pid = trim(pids[0]);
		let statm = util.read_file('/proc/' + pid + '/statm');
		if (statm) {
			let parts = split(trim(statm), ' ');
			if (length(parts) > 1) {
				memory = int(parts[1]) * 4; // RSS in KB
			}
		}
		if (memory === 0) {
			let pstatus = util.read_file('/proc/' + pid + '/status') || '';
			let vm = match(pstatus, /VmRSS:\s*([0-9]+)\s*kB/);
			if (vm && vm[1]) memory = int(vm[1]);
		}

		// Compute exact daemon uptime from /proc/uptime minus /proc/<pid>/stat start ticks (100Hz)
		let stat_raw = util.read_file('/proc/' + pid + '/stat');
		let up_raw = util.read_file('/proc/uptime');
		if (stat_raw && up_raw) {
			let rp = rindex(stat_raw, ')');
			if (rp > 0) {
				let after = split(trim(substr(stat_raw, rp + 1)), /\s+/);
				if (length(after) >= 20) {
					let start_ticks = int(after[19] || '0');
					let sys_secs = int(split(trim(split(up_raw, /\s+/)[0] || '0'), '.')[0] || '0');
					let diff_s = sys_secs - int(start_ticks / 100);
					if (diff_s > 0) uptime = diff_s;
				}
			}
		}

		if (caps.clash_api) {
			// Live Clash API telemetry using jsonfilter (one key=value per line; works with OpenWrt 25.12 export format)
			let clash_meta = get_clash_runtime_meta();
			let clash_auth = clash_auth_flag(clash_meta.secret);
			let conn_stats = util.exec_cmd(
				"raw=$(curl -s -m 1" + clash_auth + "http://127.0.0.1:" + clash_meta.port + "/connections 2>/dev/null); " +
				"if [ -n \"$raw\" ]; then " +
				"dl=$(printf '%s' \"$raw\" | jsonfilter -e '@.downloadTotal' 2>/dev/null); " +
				"ul=$(printf '%s' \"$raw\" | jsonfilter -e '@.uploadTotal' 2>/dev/null); " +
				"mem=$(printf '%s' \"$raw\" | jsonfilter -e '@.memory' 2>/dev/null); " +
				"cnt=$(printf '%s' \"$raw\" | jsonfilter -e '@.connections[*].id' 2>/dev/null | wc -l); " +
				"printf 'dl=%s\\nul=%s\\nmem=%s\\ncnt=%s\\n' \"${dl:-0}\" \"${ul:-0}\" \"${mem:-0}\" \"${cnt:-0}\"; " +
				"fi"
			);
			if (conn_stats && length(trim(conn_stats)) > 0) {
				stats_source = 'clash_api';
				for (let line in split(conn_stats, '\n')) {
					let kv = split(trim(line), '=');
					if (length(kv) === 2) {
						let k = trim(kv[0]);
						let v = replace(kv[1], /[^0-9]/g, '');
						if (k === 'dl') traffic.down = int(v || 0);
						else if (k === 'ul') traffic.up = int(v || 0);
						else if (k === 'cnt') connections_count = int(v || 0);
						else if (k === 'mem' && memory === 0) memory = int(int(v || 0) / 1024);
					}
				}
			}

			let proxy_raw = util.exec_cmd('curl -s -m 1' + clash_auth + 'http://127.0.0.1:' + clash_meta.port + '/proxies/' + url_encode(clash_meta.selector_tag) + ' 2>/dev/null');
			if (proxy_raw && length(trim(proxy_raw)) > 0) {
				try {
					let po = json(proxy_raw);
					if (po && po.now) {
						active_node = po.now;
						if (active_node !== 'direct') {
							let sub_raw = util.exec_cmd('curl -s -m 1' + clash_auth + 'http://127.0.0.1:' + clash_meta.port + '/proxies/' + url_encode(active_node) + ' 2>/dev/null');
							if (sub_raw && length(trim(sub_raw)) > 0) {
								try {
									let po2 = json(sub_raw);
									if (po2 && po2.now && po2.now !== active_node) {
										resolved_node = po2.now;
									}
								} catch (e2) {}
							}
						}
					}
				} catch (e) {}
			}
		} else {
			stats_source = 'tiny_no_clash';
			active_node = trim('' + (m.current_node || '')) || 'auto';
		}
		if (length(active_node) === 0) {
			active_node = trim('' + (m.current_node || '')) || 'auto';
		}
	}

	return {
		running: running,
		pid: pid_str,
		memory: memory,
		uptime: uptime,
		connections_count: connections_count,
		active_node: active_node,
		resolved_node: resolved_node,
		mode: cur_mode,
		ipv6_proxy: cur_ipv6,
		disable_fakeip: cur_disable_fakeip,
		clash_api_enabled: caps.clash_api,
		core_variant: caps.variant,
		stats_source: stats_source,
		traffic: traffic
	};
};

export function service_action(act) {
	let action_name = act || 'restart';
	if (action_name === 'start') {
		util.exec_cmd("uci set singbox.main.enabled='1'; uci commit singbox; /etc/init.d/singbox restart");
		return { success: true, action: action_name };
	}
	if (action_name === 'stop') {
		util.exec_cmd("uci set singbox.main.enabled='0'; uci commit singbox; /etc/init.d/singbox stop");
		return { success: true, action: action_name };
	}
	if (action_name === 'restart' || action_name === 'reload') {
		util.exec_cmd("uci set singbox.main.enabled='1'; uci commit singbox; /etc/init.d/singbox restart");
		return { success: true, action: action_name };
	}
	return { success: false, error: 'Invalid action' };
};

export function get_active_nodes() {
	let raw = util.read_file('/etc/singbox/nodes.json');
	if (!raw) return [];
	try {
		let nodes = json(raw);
		return type(nodes) === 'array' ? nodes : [];
	} catch (e) {
		return [];
	}
};

export function get_current_node() {
	let tag = uci_get_opt('main', 'current_node', '');
	if (length(tag) === 0) tag = uci_get_opt('default', 'current_node', '');
	return length(tag) > 0 ? tag : 'auto';
};

export function get_features() {
	let m = uci_get_main_all();
	let bypass_iran = ('' + (m.bypass_iran || '1')) !== '0';
	let block_ads = ('' + (m.block_ads || '1')) !== '0';
	let mode = trim('' + (m.mode || ''));
	if (length(mode) === 0) mode = 'tproxy';
	let log_level = trim('' + (m.log_level || '')) || 'warn';
	let log_enabled = ('' + (m.log_enabled || '1')) !== '0';
	if (log_level === 'off') log_enabled = false;
	let ipv6_proxy = ('' + (m.ipv6_proxy || '0')) === '1';
	let disable_fakeip = ('' + (m.disable_fakeip || '1')) !== '0';
	let clash_port = trim('' + (m.clash_api_port || '')) || '9090';
	let tun_stack = trim('' + (m.tun_stack || ''));
	let current_node = trim('' + (m.current_node || ''));
	if (length(current_node) === 0) current_node = uci_get_opt('default', 'current_node', '');
	if (length(current_node) === 0) current_node = 'auto';
	return {
		bypass_iran: bypass_iran,
		block_ads: block_ads,
		mode: mode,
		tun_stack: tun_stack,
		log_level: log_level,
		log_enabled: log_enabled,
		ipv6_proxy: ipv6_proxy,
		disable_fakeip: disable_fakeip,
		clash_port: clash_port,
		current_node: current_node
	};
};

export function get_dns_settings() {
	let m = uci_get_main_all();
	let custom_remote = trim('' + (m.custom_remote_dns || ''));
	let remote_dns = length(custom_remote) > 0 ? custom_remote : (trim('' + (m.remote_dns || '')) || 'https://1.1.1.1/dns-query');

	let custom_direct = trim('' + (m.custom_direct_dns || ''));
	let direct_dns = length(custom_direct) > 0 ? custom_direct : (trim('' + (m.direct_dns || '')) || 'local');

	let dns_strategy = trim('' + (m.dns_strategy || '')) || 'prefer_ipv4';
	let dns_hijack = ('' + (m.dns_hijack || '1')) !== '0';

	return {
		remote_dns: remote_dns,
		custom_remote_dns: custom_remote,
		direct_dns: direct_dns,
		custom_direct_dns: custom_direct,
		dns_strategy: dns_strategy,
		dns_hijack: dns_hijack
	};
};

export function get_proxy_settings() {
	let m = uci_get_main_all();
	let mixed_port = int(uci_get_port('main', 'mixed_port', '2080'));
	let mixed_lan_access = ('' + (m.mixed_lan_access || '1')) !== '0';
	let mixed_user = trim('' + (m.mixed_user || ''));
	let mixed_pass = '' + (m.mixed_pass || '');
	let lan_ip = '';
	try {
		let cur = uci.cursor();
		if (cur) {
			let raw_ip = cur.get('network', 'lan', 'ipaddr');
			if (type(raw_ip) === 'string') lan_ip = replace(trim(raw_ip), /\/.*$/, '');
			else if (type(raw_ip) === 'array' && length(raw_ip) > 0) lan_ip = replace(trim('' + raw_ip[0]), /\/.*$/, '');
		}
	} catch (e) {}
	if (length(lan_ip) === 0) {
		lan_ip = trim(util.exec_cmd("ubus call network.interface.lan status 2>/dev/null | jsonfilter -e '@[\"ipv4-address\"][0].address' 2>/dev/null"));
	}
	return {
		mixed_port: mixed_port,
		mixed_lan_access: mixed_lan_access,
		mixed_user: mixed_user,
		mixed_pass: mixed_pass,
		lan_ip: lan_ip
	};
};

function internal_proxy_curl_arg() {
	let pcfg = get_proxy_settings();
	let arg = ' -x socks5h://127.0.0.1:' + pcfg.mixed_port + ' ';
	if (length(pcfg.mixed_user) > 0) {
		arg += "--proxy-user '" + util.sh_escape(pcfg.mixed_user + ':' + pcfg.mixed_pass) + "' ";
	}
	return arg;
}

function get_lan_ifname_set() {
	let ifset = {};
	try {
		let cur = uci.cursor();
		if (cur) {
			let lan_nets = [];
			cur.foreach('firewall', 'zone', function(s) {
				if (type(s) !== 'object') return;
				let zn = lc(trim('' + (s.name || '')));
				if (zn === 'lan' || zn === 'guest' || index(zn, 'lan_') === 0 || index(zn, 'guest_') === 0) {
					if (type(s.network) === 'array') {
						for (let n in s.network) push(lan_nets, '' + n);
					} else if (type(s.network) === 'string') {
						for (let n in split(trim(s.network), /\s+/)) {
							if (length(n) > 0) push(lan_nets, n);
						}
					}
					if (type(s.device) === 'array') {
						for (let d in s.device) ifset['' + d] = true;
					} else if (type(s.device) === 'string' && length(trim(s.device)) > 0) {
						ifset[trim(s.device)] = true;
					}
				}
			});
			for (let net in lan_nets) {
				let st_raw = util.exec_cmd("ubus call network.interface." + util.sh_escape(net) + " status 2>/dev/null");
				if (st_raw && length(trim(st_raw)) > 0) {
					try {
						let st_obj = json(st_raw);
						if (st_obj && st_obj.l3_device) ifset['' + st_obj.l3_device] = true;
						if (st_obj && st_obj.device) ifset['' + st_obj.device] = true;
					} catch (e) {}
				}
				let ndev = cur.get('network', net, 'device') || cur.get('network', net, 'ifname');
				if (type(ndev) === 'string' && length(trim(ndev)) > 0) ifset[trim(ndev)] = true;
			}
		}
	} catch (e) {}
	if (length(keys(ifset)) === 0) {
		ifset['br-lan'] = true;
		ifset['eth0'] = true;
	}
	return ifset;
}

function is_valid_ip_or_cidr(raw) {
	let s = trim('' + (raw || ''));
	if (length(s) === 0 || length(s) > 64) return false;
	let slash = index(s, '/');
	if (slash < 0) {
		return util.is_safe_host(s) && (!!match(s, /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) || index(s, ':') >= 0);
	}
	let addr = substr(s, 0, slash);
	let pfx = substr(s, slash + 1);
	if (!match(pfx, /^[0-9]+$/)) return false;
	let n = int(pfx);
	if (match(addr, /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/)) {
		return n >= 0 && n <= 32;
	}
	if (index(addr, ':') >= 0 && util.is_safe_host(addr)) {
		return n >= 0 && n <= 128;
	}
	return false;
}

function collect_lan_devices_raw() {
	let lan_ifs = get_lan_ifname_set();
	let by_mac = {};
	let mac_order = [];
	let ip_to_mac = {};

	let ensure_entry = function(mac_raw, ip_raw, name_raw) {
		let mac = lc(trim('' + (mac_raw || '')));
		let ip = trim('' + (ip_raw || ''));
		let key = (length(mac) > 0 && match(mac, /^[0-9a-f]{2}(:[0-9a-f]{2}){5}$/)) ? mac : ('ip:' + ip);
		if (key === 'ip:') return null;
		if (!by_mac[key]) {
			by_mac[key] = {
				mac: (substr(key, 0, 3) === 'ip:') ? '' : mac,
				ip: '',
				ips: [],
				name: '',
				iface: '',
				online: false
			};
			push(mac_order, key);
		}
		let ent = by_mac[key];
		if (length(ip) > 0) {
			if (index(ip, ':') < 0 && length(ent.ip) === 0) ent.ip = ip;
			if (index(ent.ips, ip) < 0) push(ent.ips, ip);
			ip_to_mac[ip] = key;
		}
		let nm = trim('' + (name_raw || ''));
		if (length(nm) > 0 && nm !== '*' && length(ent.name) === 0) {
			ent.name = nm;
		}
		return ent;
	};

	// 1. Live DHCPv4 leases
	let leases = util.read_file('/tmp/dhcp.leases') || '';
	for (let line in split(leases, '\n')) {
		let cols = split(trim(line), /\s+/);
		if (length(cols) >= 4) {
			let ent = ensure_entry(cols[1], cols[2], cols[3]);
			if (ent) ent.online = true;
		}
	}

	// 2. Neighbor table across LAN/Guest interfaces (ARP + IPv6 NDP)
	let neigh_out = util.exec_cmd('ip neigh show 2>/dev/null');
	for (let line in split(neigh_out || '', '\n')) {
		let t = trim(line);
		if (length(t) === 0) continue;
		if (match(t, /\b(FAILED|INCOMPLETE)\b/)) continue;
		let cols = split(t, /\s+/);
		let ip = cols[0] || '';
		if (length(ip) === 0) continue;
		if (index(ip, 'fe80:') === 0 || index(ip, 'ff00:') === 0 || index(ip, '224.') === 0) continue;
		let dev_name = '';
		let mac_addr = '';
		for (let i = 1; i < length(cols); i++) {
			if (cols[i] === 'dev' && i + 1 < length(cols)) dev_name = cols[i + 1];
			else if (cols[i] === 'lladdr' && i + 1 < length(cols)) mac_addr = cols[i + 1];
		}
		if (length(dev_name) > 0 && !lan_ifs[dev_name]) continue;
		let ent = ensure_entry(mac_addr, ip, '');
		if (ent) {
			if (length(dev_name) > 0 && length(ent.iface) === 0) ent.iface = dev_name;
			if (match(t, /\b(REACHABLE|STALE|DELAY|PROBE|PERMANENT)\b/)) {
				ent.online = true;
			}
		}
	}

	// 3. Static DHCP hosts (/etc/config/dhcp 'host' sections)
	let host_names_by_ip = {};
	try {
		let cur = uci.cursor();
		if (cur) {
			cur.foreach('dhcp', 'host', function(s) {
				if (type(s) !== 'object') return;
				let nm = trim('' + (s.name || ''));
				let sip = trim('' + (s.ip || ''));
				let macs = [];
				if (type(s.mac) === 'array') {
					for (let m in s.mac) push(macs, trim('' + m));
				} else if (type(s.mac) === 'string') {
					for (let m in split(trim(s.mac), /\s+/)) {
						if (length(m) > 0) push(macs, m);
					}
				}
				if (length(sip) > 0 && length(nm) > 0) host_names_by_ip[sip] = nm;
				if (length(macs) > 0) {
					for (let m in macs) ensure_entry(m, sip, nm);
				} else if (length(sip) > 0) {
					ensure_entry('', sip, nm);
				}
			});
		}
	} catch (e) {}

	// 4. odhcpd / dnsmasq host hints (/tmp/hosts/*) for IPv6 hostnames & offline hints
	let hosts_raw = util.exec_cmd('cat /tmp/hosts/* 2>/dev/null');
	for (let line in split(hosts_raw || '', '\n')) {
		let t = trim(line);
		if (length(t) === 0 || substr(t, 0, 1) === '#') continue;
		let cols = split(t, /\s+/);
		if (length(cols) >= 2) {
			let hip = cols[0];
			let hname = cols[1];
			if (index(hip, '127.') === 0 || hip === '::1' || index(hip, 'fe80:') === 0) continue;
			if (ip_to_mac[hip]) {
				let ent = by_mac[ip_to_mac[hip]];
				if (ent && length(ent.name) === 0 && length(hname) > 0 && hname !== 'localhost') {
					ent.name = replace(hname, /\.lan$/, '');
				}
			} else if (length(hname) > 0 && hname !== 'localhost') {
				host_names_by_ip[hip] = replace(hname, /\.lan$/, '');
			}
		}
	}
	for (let k in mac_order) {
		let ent = by_mac[k];
		if (ent && length(ent.name) === 0) {
			for (let ip in ent.ips) {
				if (host_names_by_ip[ip]) {
					ent.name = host_names_by_ip[ip];
					break;
				}
			}
		}
	}

	return { by_key: by_mac, order: mac_order, ip_to_key: ip_to_mac };
}

function normalize_saved_device_entry(s) {
	if (type(s) !== 'object') return null;
	let mac = lc(trim('' + (s.mac || '')));
	let ip = trim('' + (s.ip || ''));
	if (length(mac) === 0 && length(ip) === 0) return null;
	let mode = lc(trim('' + (s.mode || '')));
	let node = trim('' + (s.node || ''));
	let port_mode = lc(trim('' + (s.port_mode || 'all')));
	let ports = trim('' + (s.ports || ''));
	let pol = trim('' + (s.policy || ''));

	if (length(mode) === 0) {
		if (pol === 'direct') mode = 'direct';
		else if (pol === 'block') mode = 'block';
		else if (pol === 'proxy') mode = 'global';
		else if (substr(pol, 0, 5) === 'node:') {
			mode = 'global';
			if (length(node) === 0) node = trim(substr(pol, 5));
		} else {
			mode = 'default';
		}
	}
	if (mode !== 'smart' && mode !== 'global' && mode !== 'direct' && mode !== 'block') {
		mode = 'default';
	}
	if (node === 'active' || node === 'default') node = '';
	if (port_mode !== 'all' && port_mode !== 'tcp_only' && port_mode !== 'udp_only' &&
		port_mode !== 'web_only' && port_mode !== 'only_ports' && port_mode !== 'bypass_ports') {
		port_mode = 'all';
	}
	return {
		sec: s['.name'],
		mac: mac,
		ip: ip,
		name: trim('' + (s.name || '')),
		mode: mode,
		node: node,
		port_mode: port_mode,
		ports: ports,
		policy: pol || mode
	};
}

function get_saved_device_policies() {
	let list = [];
	try {
		let cur = uci.cursor();
		if (cur) {
			cur.foreach('singbox', 'device', function(s) {
				let norm = normalize_saved_device_entry(s);
				if (norm) push(list, norm);
			});
		}
	} catch (e) {}
	return list;
}

function resolve_device_rules_for_config() {
	let saved = get_saved_device_policies();
	if (length(saved) === 0) return [];
	let live = collect_lan_devices_raw();
	let rules = [];
	for (let s in saved) {
		if (!s || s.mode === 'default') continue;
		let key = (length(s.mac) > 0) ? s.mac : ('ip:' + s.ip);
		let ent = live.by_key[key];
		let ips = [];
		if (ent && length(ent.ips) > 0) {
			for (let ip in ent.ips) push(ips, ip);
		}
		if (length(s.ip) > 0 && index(ips, s.ip) < 0) {
			push(ips, s.ip);
		}
		if (length(ips) > 0) {
			push(rules, {
				ips: ips,
				mode: s.mode,
				node: s.node,
				port_mode: s.port_mode,
				ports: s.ports,
				policy: s.policy
			});
		}
	}
	return rules;
}

function get_lan_ip_set() {
	let ips = {};
	try {
		let cur = uci.cursor();
		if (cur) {
			let lan_ip = cur.get('network', 'lan', 'ipaddr');
			if (type(lan_ip) === 'string' && length(lan_ip) > 0) {
				ips[replace(trim(lan_ip), /\/.*$/, '')] = true;
			} else if (type(lan_ip) === 'array') {
				for (let a in lan_ip) ips[replace(trim('' + a), /\/.*$/, '')] = true;
			}
		}
	} catch (e) {}
	let ubus_lan = util.exec_cmd("ubus call network.interface.lan status 2>/dev/null");
	if (ubus_lan && length(trim(ubus_lan)) > 0) {
		try {
			let obj = json(ubus_lan);
			if (obj && type(obj['ipv4-address']) === 'array') {
				for (let a in obj['ipv4-address']) {
					if (a && a.address) ips[trim('' + a.address)] = true;
				}
			}
		} catch (e) {}
	}
	return ips;
}

function is_valid_wan_dns(ip, lan_ips) {
	let s = trim('' + (ip || ''));
	if (length(s) === 0) return false;
	if (s === '::1' || s === '::' || s === '0.0.0.0' || index(s, '127.') === 0) return false;
	if (lan_ips && lan_ips[s]) return false;
	return !!match(s, /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/);
}

function detect_wan_dns() {
	let lan_ips = get_lan_ip_set();
	let auto_resolv = util.read_file('/tmp/resolv.conf.d/resolv.conf.auto');
	if (auto_resolv) {
		for (let line in split(auto_resolv, '\n')) {
			let m = match(trim(line), /^nameserver\s+([0-9a-fA-F.:]+)/);
			if (m && length(m) > 1 && is_valid_wan_dns(m[1], lan_ips)) {
				util.exec_cmd('mkdir -p /tmp/singbox');
				let cached = trim(util.read_file('/tmp/singbox/last_dns') || '');
				if (cached !== m[1]) {
					util.write_file('/tmp/singbox/last_dns', m[1]);
				}
				return m[1];
			}
		}
	}
	let last_dns = trim(util.read_file('/tmp/singbox/last_dns') || '');
	if (is_valid_wan_dns(last_dns, lan_ips)) {
		return last_dns;
	}
	let ubus_wan = util.exec_cmd("ubus call network.interface.wan status 2>/dev/null");
	if (ubus_wan && length(trim(ubus_wan)) > 0) {
		try {
			let obj = json(ubus_wan);
			if (obj && type(obj['dns-server']) === 'array') {
				for (let d in obj['dns-server']) {
					if (is_valid_wan_dns(d, lan_ips)) return trim('' + d);
				}
			}
		} catch (e) {}
	}
	return '1.1.1.1';
}

function get_ntp_servers() {
	let list = [];
	try {
		let cur = uci.cursor();
		if (cur) {
			let sv = cur.get('system', 'ntp', 'server');
			if (type(sv) === 'array') {
				for (let s in sv) push(list, trim('' + s));
			} else if (type(sv) === 'string' && length(trim(sv)) > 0) {
				for (let s in split(trim(sv), /\s+/)) push(list, s);
			}
		}
	} catch (e) {}
	return list;
}

function direct_cmd(inner_sh) {
	let esc = replace(inner_sh, /'/g, "'\\''");
	return "if command -v start-stop-daemon >/dev/null 2>&1 && id -u nobody >/dev/null 2>&1; then " +
		"start-stop-daemon -S -q -c nobody -x /bin/sh -- -c '" + esc + "'; " +
		"else " + inner_sh + "; fi";
}

function resolve_wan_ip(host) {
	let h = replace(trim('' + (host || '')), /^\[|\]$/g, '');
	if (length(h) === 0 || match(h, /^[0-9.]+$/) || index(h, ':') >= 0) return '';
	if (!util.is_safe_host(h)) return '';
	let wan_dns = detect_wan_dns();
	let out = util.exec_cmd(direct_cmd("nslookup '" + util.sh_escape(h) + "' '" + util.sh_escape(wan_dns) + "' 2>/dev/null"));
	let lines = split(out || '', '\n');
	for (let line in lines) {
		let m = match(trim(line), /^Address:\s*([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)$/);
		if (m && m[1] && m[1] !== wan_dns && index(m[1], '127.') !== 0 && index(m[1], '198.18.') !== 0 && index(m[1], '198.19.') !== 0) {
			return m[1];
		}
	}
	return '';
}

function direct_resolve_flag(target, default_port) {
	let s = trim('' + (target || ''));
	let p = int(default_port || 443);
	let m_sc = match(s, /^(https?):\/\//);
	if (m_sc && length(m_sc) > 1) {
		p = (m_sc[1] === 'http') ? 80 : 443;
		s = replace(s, /^https?:\/\//, '');
	}
	s = replace(s, /\/.*$/, '');
	let mp = match(s, /^([A-Za-z0-9.-]+):([0-9]+)$/);
	if (mp && length(mp) > 2) {
		s = mp[1];
		p = int(mp[2]);
	}
	if (!match(s, /^[A-Za-z0-9.\-]+$/)) return '';
	let ip = resolve_wan_ip(s);
	if (length(ip) > 0 && match(ip, /^[0-9.]+$/)) {
		return " --resolve '" + s + ":" + p + ":" + ip + "' ";
	}
	return ' ';
}

function curl_direct_fetch(curl_args, target_url) {
	let res_flag = target_url ? direct_resolve_flag(target_url, 443) : ' ';
	let resp = util.exec_cmd(direct_cmd('curl' + res_flag + curl_args));
	if (!resp || length(trim(resp)) === 0) {
		resp = util.exec_cmd(direct_cmd('curl -4' + res_flag + curl_args));
	}
	return resp;
}

function has_global_ipv6() {
	let v6 = trim(util.exec_cmd("ip -6 route show default 2>/dev/null"));
	return length(v6) > 0;
}

function get_cached_proxy_v6(node_key) {
	let cached = util.read_json('/tmp/singbox/proxy_v6_cap.json');
	if (type(cached) === 'object' && cached.node === node_key && type(cached.has_v6) === 'bool') {
		let ts = int(cached.ts || 0);
		if (ts > 0 && (time() - ts) < 300) {
			return cached.has_v6;
		}
	}
	return null;
}

function probe_proxy_ipv6_sync(node_key) {
	let px_arg = internal_proxy_curl_arg();
	let raw_v6 = trim(util.exec_cmd("curl -s -6" + px_arg + "--connect-timeout 2 --max-time 2 'https://api6.ipify.org' 2>/dev/null"));
	if (length(raw_v6) === 0 || index(raw_v6, ':') < 0) {
		raw_v6 = trim(util.exec_cmd("curl -s -6" + px_arg + "--connect-timeout 2 --max-time 2 'https://v6.ident.me' 2>/dev/null"));
	}
	let has_v6 = !!(match(raw_v6, /^[0-9a-fA-F:]+$/) && index(raw_v6, ':') >= 0);
	util.exec_cmd('mkdir -p /tmp/singbox');
	util.write_json('/tmp/singbox/proxy_v6_cap.json', {
		node: node_key,
		has_v6: has_v6,
		ts: time()
	});
	return has_v6;
}

function resolve_proxy_has_ipv6(feat, target_node) {
	if (!feat || !feat.ipv6_proxy) return true;
	let c = get_cached_proxy_v6(target_node || feat.current_node || 'auto');
	if (c !== null) return c;
	return false;
}

function resolve_auto_tag_from_conf(conf) {
	if (conf && type(conf.outbounds) === 'array') {
		for (let ob in conf.outbounds) {
			if (ob && ob.type === 'urltest' && ob.tag) {
				return ob.tag;
			}
		}
	}
	return 'auto';
}

export function get_mem_total_mb() {
	let mem_raw = util.read_file('/proc/meminfo') || '';
	let mt = match(mem_raw, /MemTotal:\s*([0-9]+)\s*kB/);
	if (mt && mt[1]) return int(int(mt[1]) / 1024);
	return 0;
};

export function get_mem_avail_mb() {
	let mem_raw = util.read_file('/proc/meminfo') || '';
	let ma = match(mem_raw, /MemAvailable:\s*([0-9]+)\s*kB/);
	if (ma && ma[1]) return int(int(ma[1]) / 1024);
	let mf = match(mem_raw, /MemFree:\s*([0-9]+)\s*kB/);
	if (mf && mf[1]) return int(int(mf[1]) / 1024);
	return 0;
};

export function generate_active_config(default_node) {
	let target_node = default_node || get_current_node();
	let feat = get_features();
	let pcfg = get_proxy_settings();
	let dev_rules = resolve_device_rules_for_config();
	let ipv6_ok = has_global_ipv6();
	let proxy_v6_ok = resolve_proxy_has_ipv6(feat, target_node);
	let mem_total_mb = get_mem_total_mb();
	let wan_dns = detect_wan_dns();
	let ntp_servers = get_ntp_servers();
	let caps = detect_core_capabilities();
	util.exec_cmd('mkdir -p /tmp/singbox');
	util.write_file('/tmp/singbox/proxy_v6_applied', proxy_v6_ok ? '1' : '0');
	let raw_profile = util.read_file('/etc/singbox/profile_raw.json');
	if (raw_profile && parser.is_full_singbox_profile(raw_profile)) {
		let full_obj = json(raw_profile);
		let conf = parser.adapt_full_profile(full_obj, {
			clash_api_port: feat.clash_port,
			clash_api_enabled: caps.clash_api,
			mixed_port: pcfg.mixed_port,
			mixed_lan_access: pcfg.mixed_lan_access,
			mixed_user: pcfg.mixed_user,
			mixed_pass: pcfg.mixed_pass,
			device_rules: dev_rules,
			wan_dns: wan_dns,
			ntp_servers: ntp_servers,
			default_node: target_node,
			mode: feat.mode,
			tun_stack: feat.tun_stack,
			log_level: feat.log_level,
			log_enabled: feat.log_enabled,
			has_ipv6: ipv6_ok,
			proxy_has_ipv6: proxy_v6_ok,
			ipv6_proxy: feat.ipv6_proxy,
			disable_fakeip: feat.disable_fakeip,
			block_ads: feat.block_ads,
			bypass_iran: feat.bypass_iran,
			mem_total_mb: mem_total_mb
		});
		util.write_json('/tmp/singbox/config.json', conf);
		return { full_profile: true, path: '/tmp/singbox/config.json' };
	}

	let nodes = get_active_nodes();
	let dns_cfg = get_dns_settings();
	let tproxy_port = int(uci_get_port('main', 'tproxy_port', '1536'));
	let clash_port = int(uci_get_port('main', 'clash_api_port', '9090'));
	let conf = gen.generate_config({
		nodes: nodes,
		tproxy_port: tproxy_port,
		mixed_port: pcfg.mixed_port,
		mixed_lan_access: pcfg.mixed_lan_access,
		mixed_user: pcfg.mixed_user,
		mixed_pass: pcfg.mixed_pass,
		device_rules: dev_rules,
		clash_api_port: clash_port,
		clash_api_enabled: caps.clash_api,
		bypass_iran: feat.bypass_iran,
		block_ads: feat.block_ads,
		default_node: target_node,
		mode: feat.mode,
		tun_stack: feat.tun_stack,
		log_level: feat.log_level,
		log_enabled: feat.log_enabled,
		has_ipv6: ipv6_ok,
		proxy_has_ipv6: proxy_v6_ok,
		ipv6_proxy: feat.ipv6_proxy,
		disable_fakeip: feat.disable_fakeip,
		wan_dns: wan_dns,
		ntp_servers: ntp_servers,
		remote_dns: dns_cfg.remote_dns,
		custom_remote_dns: dns_cfg.custom_remote_dns,
		direct_dns: dns_cfg.direct_dns,
		custom_direct_dns: dns_cfg.custom_direct_dns,
		dns_strategy: dns_cfg.dns_strategy,
		dns_hijack: dns_cfg.dns_hijack,
		mem_total_mb: mem_total_mb
	});
	util.write_json('/tmp/singbox/config.json', conf);
	return { full_profile: false, path: '/tmp/singbox/config.json' };
};

export function probe_proxy_v6_and_sync() {
	let feat = get_features();
	if (!feat.ipv6_proxy) return { success: true, skipped: true };
	let st = get_service_status();
	if (!st.running) return { success: false, error: 'Sing-box is not running' };
	let node_key = feat.current_node || 'auto';
	let cached = get_cached_proxy_v6(node_key);
	let has_v6 = (cached !== null) ? cached : probe_proxy_ipv6_sync(node_key);
	let applied = (trim(util.read_file('/tmp/singbox/proxy_v6_applied') || '0') === '1');
	if (has_v6 !== applied) {
		generate_active_config(feat.current_node);
		let chk = util.exec_cmd('/usr/bin/sing-box check -c /tmp/singbox/config.json && echo __SB_OK__');
		if (index(chk, '__SB_OK__') >= 0) {
			service_action('restart');
			return { success: true, has_v6: has_v6, reloaded: true };
		}
	}
	return { success: true, has_v6: has_v6, reloaded: false };
};

function selector_tags_match(prev_conf, cur_conf, selector_tag) {
	if (type(prev_conf) !== 'object' || type(cur_conf) !== 'object') return false;
	if (type(prev_conf.outbounds) !== 'array' || type(cur_conf.outbounds) !== 'array') return false;
	let find_sel = function(c) {
		for (let ob in c.outbounds) {
			if (ob && ob.type === 'selector' && ob.tag === selector_tag) return ob;
		}
		return null;
	};
	let ps = find_sel(prev_conf);
	let cs = find_sel(cur_conf);
	if (!ps || !cs || type(ps.outbounds) !== 'array' || type(cs.outbounds) !== 'array') return false;
	if (length(ps.outbounds) !== length(cs.outbounds)) return false;
	for (let i = 0; i < length(ps.outbounds); i++) {
		if (ps.outbounds[i] !== cs.outbounds[i]) return false;
	}
	return true;
}

export function select_node(tag) {
	if (!tag) return { success: false, error: 'Empty tag' };
	let safe_tag = trim(tag);
	let prev_conf = util.read_json('/tmp/singbox/config.json');
	util.exec_cmd('rm -f /tmp/singbox/proxy_v6_cap.json');
	generate_active_config(safe_tag);

	let cur_conf = util.read_json('/tmp/singbox/config.json');
	let auto_tag = resolve_auto_tag_from_conf(cur_conf);
	let is_auto = (safe_tag === 'auto' || safe_tag === auto_tag);
	let uci_tag = is_auto ? 'auto' : safe_tag;
	let resolved_tag = is_auto ? auto_tag : safe_tag;

	let escaped_tag = util.sh_escape(uci_tag);
	util.exec_cmd("uci set singbox.main.current_node='" + escaped_tag + "'; uci commit singbox");

	let st = get_service_status();
	let meta = get_clash_runtime_meta();
	let auth_hdr = clash_auth_flag(meta.secret);
	let can_hot_switch = st.running && selector_tags_match(prev_conf, cur_conf, meta.selector_tag);
	let hot_switched = false;

	if (can_hot_switch) {
		let put_data = sprintf('%J', { name: resolved_tag });
		let put_url = 'http://127.0.0.1:' + meta.port + '/proxies/' + url_encode(meta.selector_tag);
		let http_code = trim(util.exec_cmd("curl -s -o /dev/null -w '%{http_code}' --connect-timeout 2 -X PUT" + auth_hdr + "-H 'Content-Type: application/json' -d '" + util.sh_escape(put_data) + "' '" + put_url + "' 2>/dev/null"));

		if (substr(http_code, 0, 1) === '2') {
			hot_switched = true;
			// Immediately sever stale connections & flush DNS caches cleanly
			util.exec_cmd("curl -s --connect-timeout 2 -X DELETE" + auth_hdr + "'http://127.0.0.1:" + meta.port + "/connections' 2>/dev/null; " +
				"curl -s --connect-timeout 2 -X POST" + auth_hdr + "'http://127.0.0.1:" + meta.port + "/dns/flush' 2>/dev/null; " +
				"killall -HUP dnsmasq 2>/dev/null");
			if (get_features().ipv6_proxy) {
				util.exec_cmd('(sleep 1 && /usr/bin/singbox-ctl probe-v6) </dev/null >/dev/null 2>&1 &');
			}
		}
	}

	if (!hot_switched) {
		let enabled = uci_get_opt('main', 'enabled', '0');
		if (st.running || enabled === '1') {
			service_action('restart');
		}
	}
	return { success: true, current_node: resolved_tag, uci_node: uci_tag, hot_switched: hot_switched };
};

function apply_ipv6_lan_state(enable) {
	let saved_path = '/etc/singbox/v6_saved.json';
	if (enable) {
		if (!util.file_exists(saved_path)) {
			let snap = {
				filter_aaaa: trim(util.exec_cmd('uci -q get dhcp.@dnsmasq[0].filter_aaaa || echo ""')),
				ra: trim(util.exec_cmd('uci -q get dhcp.lan.ra || echo ""')),
				dhcpv6: trim(util.exec_cmd('uci -q get dhcp.lan.dhcpv6 || echo ""')),
				ra_default: trim(util.exec_cmd('uci -q get dhcp.lan.ra_default || echo ""')),
				ra_slaac: trim(util.exec_cmd('uci -q get dhcp.lan.ra_slaac || echo ""')),
				ra_flags: trim(util.exec_cmd('uci -q get dhcp.lan.ra_flags || echo ""')),
				ip6assign: trim(util.exec_cmd('uci -q get network.lan.ip6assign || echo ""'))
			};
			util.write_json(saved_path, snap);
		}
		let ula = trim(util.exec_cmd('uci -q get network.globals.ula_prefix || echo ""'));
		let cur_ip6assign = trim(util.exec_cmd('uci -q get network.lan.ip6assign || echo ""'));
		let net_changed = false;
		if (length(ula) === 0) {
			let rand_hex = trim(util.exec_cmd("tr -dc 'a-f0-9' < /proc/sys/kernel/random/uuid 2>/dev/null | cut -c1-10"));
			if (length(rand_hex) < 10) rand_hex = '4b62c75bf8';
			util.exec_cmd("uci set network.globals=globals; uci set network.globals.ula_prefix='fd" + substr(rand_hex, 0, 2) + ":" + substr(rand_hex, 2, 4) + ":" + substr(rand_hex, 6, 4) + "::/48'");
			net_changed = true;
		}
		if (cur_ip6assign !== '64') {
			util.exec_cmd("uci set network.lan.ip6assign='64'");
			net_changed = true;
		}
		if (net_changed) {
			util.exec_cmd('uci commit network; ubus call network reload 2>/dev/null || /etc/init.d/network reload 2>/dev/null; sleep 1');
		}
		let cur_fa = trim(util.exec_cmd('uci -q get dhcp.@dnsmasq[0].filter_aaaa || echo "0"'));
		let cur_ra = trim(util.exec_cmd('uci -q get dhcp.lan.ra || echo ""'));
		let cur_d6 = trim(util.exec_cmd('uci -q get dhcp.lan.dhcpv6 || echo ""'));
		let cur_rad = trim(util.exec_cmd('uci -q get dhcp.lan.ra_default || echo ""'));
		let cur_ras = trim(util.exec_cmd('uci -q get dhcp.lan.ra_slaac || echo ""'));
		if (cur_fa !== '0' || cur_ra !== 'server' || cur_d6 !== 'server' || cur_rad !== '1' || cur_ras !== '1') {
			util.exec_cmd("uci set dhcp.@dnsmasq[0].filter_aaaa='0'; " +
				"uci set dhcp.lan.ra='server'; " +
				"uci set dhcp.lan.dhcpv6='server'; " +
				"uci set dhcp.lan.ra_default='1'; " +
				"uci set dhcp.lan.ra_slaac='1'; " +
				"uci -q delete dhcp.lan.ra_flags; " +
				"uci add_list dhcp.lan.ra_flags='other-config'; " +
				"uci commit dhcp; " +
				"/etc/init.d/odhcpd restart >/dev/null 2>&1 || true; " +
				"/etc/init.d/dnsmasq restart >/dev/null 2>&1 || true");
		}
	} else {
		let snap = util.read_json(saved_path);
		if (type(snap) === 'object') {
			let set_or_del = function(key, val) {
				let v = trim('' + (val || ''));
				if (length(v) > 0) {
					return "uci set " + key + "='" + replace(v, /'/g, "'\\''") + "'; ";
				}
				return "uci -q delete " + key + "; ";
			};
			let dhcp_cmd = set_or_del('dhcp.@dnsmasq[0].filter_aaaa', snap.filter_aaaa) +
				set_or_del('dhcp.lan.ra', snap.ra) +
				set_or_del('dhcp.lan.dhcpv6', snap.dhcpv6) +
				set_or_del('dhcp.lan.ra_default', snap.ra_default) +
				set_or_del('dhcp.lan.ra_slaac', snap.ra_slaac) +
				'uci -q delete dhcp.lan.ra_flags; ';
			if (snap.ra_flags && length(trim(snap.ra_flags)) > 0) {
				for (let flg in split(trim(snap.ra_flags), /\s+/)) {
					if (length(flg) > 0) {
						dhcp_cmd += "uci add_list dhcp.lan.ra_flags='" + replace(flg, /'/g, "'\\''") + "'; ";
					}
				}
			}
			dhcp_cmd += 'uci commit dhcp; /etc/init.d/odhcpd restart >/dev/null 2>&1 || true; /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true';
			util.exec_cmd(dhcp_cmd);

			let cur_a = trim(util.exec_cmd('uci -q get network.lan.ip6assign || echo ""'));
			let prev_a = trim('' + (snap.ip6assign || ''));
			if (cur_a !== prev_a) {
				util.exec_cmd(set_or_del('network.lan.ip6assign', prev_a) + 'uci commit network; ubus call network reload 2>/dev/null || /etc/init.d/network reload 2>/dev/null');
			}
			util.exec_cmd("rm -f '" + saved_path + "'");
		}
	}
}

export function toggle_feature(feature, enable) {
	let val = enable ? '1' : '0';
	if (feature === 'bypass_iran') {
		util.exec_cmd("uci set singbox.main.bypass_iran='" + val + "'; uci commit singbox");
	} else if (feature === 'block_ads') {
		util.exec_cmd("uci set singbox.main.block_ads='" + val + "'; uci commit singbox");
	} else if (feature === 'ipv6_proxy') {
		let prev = get_features();
		let next_v6 = (val === '1');
		util.exec_cmd("uci set singbox.main.ipv6_proxy='" + val + "'; uci commit singbox");
		generate_active_config(prev.current_node);
		let chk = util.exec_cmd('/usr/bin/sing-box check -c /tmp/singbox/config.json && echo __SB_OK__');
		if (index(chk, '__SB_OK__') < 0) {
			util.exec_cmd("uci set singbox.main.ipv6_proxy='" + (prev.ipv6_proxy ? '1' : '0') + "'; uci commit singbox");
			generate_active_config(prev.current_node);
			return { success: false, error: trim(chk) || 'sing-box config validation failed' };
		}
		if (next_v6) {
			apply_ipv6_lan_state(true);
		} else if (util.file_exists('/etc/singbox/v6_saved.json')) {
			apply_ipv6_lan_state(false);
		}
		service_action('restart');
		return { success: true, feature: feature, enabled: next_v6 };
	} else if (feature === 'disable_fakeip') {
		let prev = get_features();
		let next_real = (val === '1');
		util.exec_cmd("uci set singbox.main.disable_fakeip='" + val + "'; uci commit singbox");
		generate_active_config(prev.current_node);
		let chk = util.exec_cmd('/usr/bin/sing-box check -c /tmp/singbox/config.json && echo __SB_OK__');
		if (index(chk, '__SB_OK__') < 0) {
			util.exec_cmd("uci set singbox.main.disable_fakeip='" + (prev.disable_fakeip ? '1' : '0') + "'; uci commit singbox");
			generate_active_config(prev.current_node);
			return { success: false, error: trim(chk) || 'sing-box config validation failed' };
		}
		util.exec_cmd('/etc/init.d/singbox stop >/dev/null 2>&1 || true; rm -f /tmp/singbox_cache.db');
		service_action('start');
		flush_network_caches();
		return { success: true, feature: feature, enabled: next_real };
	} else {
		return { success: false, error: 'Unknown feature' };
	}
	generate_active_config(get_current_node());
	service_action('restart');
	flush_network_caches();
	return { success: true, feature: feature, enabled: enable };
};

export function toggle_log(enabled) {
	let is_on = (enabled === true || enabled === 1 || enabled === '1' || enabled === 'true');
	let val = is_on ? '1' : '0';
	let cur_lvl = trim(uci_get_opt('main', 'log_level', 'warn'));
	if (is_on && cur_lvl === 'off') {
		util.exec_cmd("uci set singbox.main.log_level='warn'; uci set singbox.main.log_enabled='1'; uci commit singbox");
	} else {
		util.exec_cmd("uci set singbox.main.log_enabled='" + val + "'; uci commit singbox");
	}
	let prev = get_features();
	generate_active_config(prev.current_node);
	let st = get_service_status();
	let restarted = false;
	if (st.running) {
		service_action('restart');
		restarted = true;
	}
	return { success: true, log_enabled: is_on, restarted: restarted };
};

export function save_core_settings(mode, log_level, log_enabled, ipv6_proxy, disable_fakeip) {
	let safe_mode = trim(mode || '');
	if (safe_mode !== 'tproxy' && safe_mode !== 'tun') {
		return { success: false, error: 'Invalid proxy mode: ' + safe_mode };
	}
	let safe_log = trim(log_level || '');
	if (safe_log !== 'warn' && safe_log !== 'info' && safe_log !== 'debug' && safe_log !== 'trace' && safe_log !== 'error') {
		return { success: false, error: 'Invalid log level: ' + safe_log };
	}

	let prev = get_features();
	let prev_cfg = util.read_file('/tmp/singbox/config.json');

	let log_en_val = (log_enabled === false || log_enabled === 0 || log_enabled === '0' || log_enabled === 'false') ? '0' : '1';
	let v6_bool = prev.ipv6_proxy;
	if (ipv6_proxy !== null) {
		v6_bool = (ipv6_proxy === true || ipv6_proxy === 1 || ipv6_proxy === '1' || ipv6_proxy === 'true');
	}
	let v6_val = v6_bool ? '1' : '0';

	let df_bool = prev.disable_fakeip;
	if (disable_fakeip !== null) {
		df_bool = (disable_fakeip === true || disable_fakeip === 1 || disable_fakeip === '1' || disable_fakeip === 'true');
	}
	let df_val = df_bool ? '1' : '0';
	let fakeip_changed = (df_bool !== prev.disable_fakeip);

	util.exec_cmd("uci set singbox.main.mode='" + safe_mode + "'; uci set singbox.main.log_level='" + safe_log + "'; uci set singbox.main.log_enabled='" + log_en_val + "'; uci set singbox.main.ipv6_proxy='" + v6_val + "'; uci set singbox.main.disable_fakeip='" + df_val + "'; uci commit singbox");
	generate_active_config(prev.current_node);

	let chk = util.exec_cmd('/usr/bin/sing-box check -c /tmp/singbox/config.json && echo __SB_OK__');
	if (index(chk, '__SB_OK__') < 0) {
		util.exec_cmd("uci set singbox.main.mode='" + util.sh_escape(prev.mode) + "'; uci set singbox.main.log_level='" + util.sh_escape(prev.log_level) + "'; uci set singbox.main.log_enabled='" + (prev.log_enabled ? '1' : '0') + "'; uci set singbox.main.ipv6_proxy='" + (prev.ipv6_proxy ? '1' : '0') + "'; uci set singbox.main.disable_fakeip='" + (prev.disable_fakeip ? '1' : '0') + "'; uci commit singbox");
		if (prev_cfg) util.write_file('/tmp/singbox/config.json', prev_cfg);
		return { success: false, error: trim(chk) || 'sing-box config validation failed' };
	}

	if (v6_bool) {
		apply_ipv6_lan_state(true);
	} else if (util.file_exists('/etc/singbox/v6_saved.json')) {
		apply_ipv6_lan_state(false);
	}

	let st = get_service_status();
	let enabled = uci_get_opt('main', 'enabled', '0');
	let restarted = false;
	if (st.running || enabled === '1') {
		if (fakeip_changed) {
			util.exec_cmd('/etc/init.d/singbox stop >/dev/null 2>&1 || true; rm -f /tmp/singbox_cache.db');
			service_action('start');
			flush_network_caches();
		} else {
			service_action('restart');
		}
		restarted = true;
	} else if (fakeip_changed) {
		util.exec_cmd('rm -f /tmp/singbox_cache.db; killall -HUP dnsmasq 2>/dev/null || true');
	}

	return {
		success: true,
		mode: safe_mode,
		log_level: safe_log,
		log_enabled: (log_en_val === '1'),
		ipv6_proxy: v6_bool,
		disable_fakeip: df_bool,
		restarted: restarted
	};
};

export function save_dns_settings(remote_dns, direct_dns, dns_strategy, dns_hijack) {
	let m = uci_get_main_all();
	let safe_remote = trim('' + (remote_dns || '')) || 'https://1.1.1.1/dns-query';
	let safe_direct = trim('' + (direct_dns || '')) || 'local';
	let safe_strat = trim('' + (dns_strategy || '')) || 'prefer_ipv4';
	let is_safe_dns_str = function(s) {
		if (length(s) === 0 || length(s) > 256) return false;
		let bad = [' ', '\t', '\r', '\n', ';', '"', "'", '`', '\\', '$', '|', '&', '<', '>', '(', ')', '{', '}'];
		for (let ch in bad) {
			if (index(s, ch) >= 0) return false;
		}
		return true;
	};
	if (!is_safe_dns_str(safe_remote)) {
		return { success: false, error: 'Invalid Remote DNS format' };
	}
	if (!is_safe_dns_str(safe_direct)) {
		return { success: false, error: 'Invalid Direct DNS format' };
	}
	if (safe_strat !== 'prefer_ipv4' && safe_strat !== 'prefer_ipv6' && safe_strat !== 'ipv4_only' && safe_strat !== 'ipv6_only') {
		return { success: false, error: 'Invalid DNS strategy: ' + safe_strat };
	}
	let hijack_val = (dns_hijack === false || dns_hijack === 0 || dns_hijack === '0' || dns_hijack === 'false') ? '0' : '1';

	let prev_remote = trim('' + (m.remote_dns || 'https://1.1.1.1/dns-query'));
	let prev_custom_remote = trim('' + (m.custom_remote_dns || ''));
	let prev_direct = trim('' + (m.direct_dns || 'local'));
	let prev_custom_direct = trim('' + (m.custom_direct_dns || ''));
	let prev_strat = trim('' + (m.dns_strategy || 'prefer_ipv4'));
	let prev_hijack = ('' + (m.dns_hijack || '1')) !== '0' ? '1' : '0';
	let prev_cfg = util.read_file('/tmp/singbox/config.json');

	let esc = function(v) { return replace(v, /'/g, "'\\''"); };
	util.exec_cmd("uci set singbox.main.remote_dns='" + esc(safe_remote) + "'; " +
		"uci -q delete singbox.main.custom_remote_dns; " +
		"uci set singbox.main.direct_dns='" + esc(safe_direct) + "'; " +
		"uci -q delete singbox.main.custom_direct_dns; " +
		"uci set singbox.main.dns_strategy='" + safe_strat + "'; " +
		"uci set singbox.main.dns_hijack='" + hijack_val + "'; " +
		"uci commit singbox");

	let feat = get_features();
	let gen_res = generate_active_config(feat.current_node);
	let chk = util.exec_cmd('/usr/bin/sing-box check -c /tmp/singbox/config.json && echo __SB_OK__');
	if (index(chk, '__SB_OK__') < 0) {
		let rb = "uci set singbox.main.remote_dns='" + esc(prev_remote) + "'; " +
			(length(prev_custom_remote) > 0 ? ("uci set singbox.main.custom_remote_dns='" + esc(prev_custom_remote) + "'; ") : "uci -q delete singbox.main.custom_remote_dns; ") +
			"uci set singbox.main.direct_dns='" + esc(prev_direct) + "'; " +
			(length(prev_custom_direct) > 0 ? ("uci set singbox.main.custom_direct_dns='" + esc(prev_custom_direct) + "'; ") : "uci -q delete singbox.main.custom_direct_dns; ") +
			"uci set singbox.main.dns_strategy='" + esc(prev_strat) + "'; " +
			"uci set singbox.main.dns_hijack='" + prev_hijack + "'; uci commit singbox";
		util.exec_cmd(rb);
		if (prev_cfg) util.write_file('/tmp/singbox/config.json', prev_cfg);
		return { success: false, error: trim(chk) || 'sing-box DNS validation failed' };
	}

	let st = get_service_status();
	let enabled = uci_get_opt('main', 'enabled', '0');
	let restarted = false;
	if (st.running || enabled === '1') {
		service_action('restart');
		restarted = true;
	}
	return {
		success: true,
		remote_dns: safe_remote,
		direct_dns: safe_direct,
		dns_strategy: safe_strat,
		dns_hijack: (hijack_val === '1'),
		full_profile: (gen_res && gen_res.full_profile === true),
		restarted: restarted
	};
};

export function save_proxy_settings(mixed_port, mixed_lan_access, mixed_user, mixed_pass) {
	let mport = int(mixed_port || 0);
	if (mport < 1 || mport > 65535) {
		return { success: false, error: 'Proxy port must be between 1 and 65535.' };
	}
	let feat = get_features();
	let tport = int(uci_get_port('main', 'tproxy_port', '1536'));
	let cport = int(feat.clash_port || 9090);
	if (mport === tport || mport === cport || mport === 6450 || mport === 53 || mport === 80 || mport === 443 || mport === 22) {
		return { success: false, error: 'Port ' + mport + ' conflicts with router/sing-box system ports.' };
	}

	let mu = trim('' + (mixed_user || ''));
	let mp = '' + (mixed_pass || '');
	if (length(mu) > 64 || length(mp) > 64 || match(mu, /[\r\n\t]/) || match(mp, /[\r\n\t]/)) {
		return { success: false, error: 'Invalid proxy username or password.' };
	}
	if (length(mu) === 0) mp = '';

	let lan_val = (mixed_lan_access === true || mixed_lan_access === 1 || mixed_lan_access === '1' || mixed_lan_access === 'true') ? '1' : '0';

	let prev = get_proxy_settings();
	let prev_cfg = util.read_file('/tmp/singbox/config.json');
	let esc = util.sh_escape;

	let apply_cmd = "uci set singbox.main.mixed_port='" + mport + "'; " +
		"uci set singbox.main.mixed_lan_access='" + lan_val + "'; ";
	if (length(mu) > 0) {
		apply_cmd += "uci set singbox.main.mixed_user='" + esc(mu) + "'; uci set singbox.main.mixed_pass='" + esc(mp) + "'; ";
	} else {
		apply_cmd += "uci -q delete singbox.main.mixed_user; uci -q delete singbox.main.mixed_pass; ";
	}
	apply_cmd += "uci commit singbox";
	util.exec_cmd(apply_cmd);

	generate_active_config(feat.current_node);
	let chk = util.exec_cmd('/usr/bin/sing-box check -c /tmp/singbox/config.json && echo __SB_OK__');
	if (index(chk, '__SB_OK__') < 0) {
		let rb = "uci set singbox.main.mixed_port='" + prev.mixed_port + "'; " +
			"uci set singbox.main.mixed_lan_access='" + (prev.mixed_lan_access ? '1' : '0') + "'; ";
		if (length(prev.mixed_user) > 0) {
			rb += "uci set singbox.main.mixed_user='" + esc(prev.mixed_user) + "'; uci set singbox.main.mixed_pass='" + esc(prev.mixed_pass) + "'; ";
		} else {
			rb += "uci -q delete singbox.main.mixed_user; uci -q delete singbox.main.mixed_pass; ";
		}
		rb += "uci commit singbox";
		util.exec_cmd(rb);
		if (prev_cfg) util.write_file('/tmp/singbox/config.json', prev_cfg);
		return { success: false, error: trim(chk) || 'sing-box proxy config validation failed' };
	}

	let st = get_service_status();
	let enabled = uci_get_opt('main', 'enabled', '0');
	let restarted = false;
	if (st.running || enabled === '1') {
		service_action('restart');
		restarted = true;
	}
	return {
		success: true,
		mixed_port: mport,
		mixed_lan_access: (lan_val === '1'),
		mixed_user: mu,
		restarted: restarted
	};
};

export function get_lan_devices() {
	let live = collect_lan_devices_raw();
	let saved = get_saved_device_policies();
	let saved_by_key = {};
	for (let s in saved) {
		let k = (length(s.mac) > 0) ? s.mac : ('ip:' + s.ip);
		saved_by_key[k] = s;
	}

	// Enrich with Clash API connection counts & traffic per LAN client IP
	let conn_stats = {};
	let router_ips = get_lan_ip_set();
	let meta = get_clash_runtime_meta();
	let auth = clash_auth_flag(meta.secret);
	let raw_c = util.exec_cmd('curl -s -m 2' + auth + 'http://127.0.0.1:' + meta.port + '/connections 2>/dev/null');
	if (raw_c && length(trim(raw_c)) > 0) {
		try {
			let cobj = json(raw_c);
			for (let c in (cobj.connections || [])) {
				if (!c || type(c.metadata) !== 'object') continue;
				let sip = trim('' + (c.metadata.sourceIP || ''));
				if (length(sip) === 0 || sip === '127.0.0.1' || sip === '::1') continue;
				if (!conn_stats[sip]) conn_stats[sip] = { count: 0, up: 0, down: 0 };
				conn_stats[sip].count += 1;
				conn_stats[sip].up += int(c.upload || 0);
				conn_stats[sip].down += int(c.download || 0);
				// Also include routed LAN/subnet client IPs visible only via live connections
				if (!live.ip_to_key[sip] && !router_ips[sip] && index(sip, '127.') !== 0) {
					let k_sip = 'ip:' + sip;
					if (!live.by_key[k_sip]) {
						live.by_key[k_sip] = {
							mac: '',
							ip: sip,
							ips: [sip],
							name: '',
							iface: 'routed',
							online: true
						};
						push(live.order, k_sip);
					}
					live.ip_to_key[sip] = k_sip;
				}
			}
		} catch (e) {}
	}

	let devices = [];
	let seen = {};
	for (let k in live.order) {
		let ent = live.by_key[k];
		let pol_obj = saved_by_key[k];
		seen[k] = true;
		let conns = 0;
		let up_b = 0;
		let down_b = 0;
		for (let ip in ent.ips) {
			if (conn_stats[ip]) {
				conns += conn_stats[ip].count;
				up_b += conn_stats[ip].up;
				down_b += conn_stats[ip].down;
			}
		}
		push(devices, {
			sec: pol_obj ? pol_obj.sec : '',
			mac: ent.mac,
			ip: ent.ip || (length(ent.ips) > 0 ? ent.ips[0] : ''),
			ips: ent.ips,
			name: ent.name || (pol_obj ? pol_obj.name : ''),
			iface: ent.iface,
			online: ent.online,
			manual: false,
			mode: pol_obj ? pol_obj.mode : 'default',
			node: pol_obj ? pol_obj.node : '',
			port_mode: pol_obj ? pol_obj.port_mode : 'all',
			ports: pol_obj ? pol_obj.ports : '',
			policy: pol_obj ? pol_obj.policy : 'default',
			connections: conns,
			upload: up_b,
			download: down_b
		});
	}

	for (let s in saved) {
		let k = (length(s.mac) > 0) ? s.mac : ('ip:' + s.ip);
		if (!seen[k]) {
			let is_cidr = (length(s.ip) > 0 && index(s.ip, '/') >= 0);
			let st = (!is_cidr && conn_stats[s.ip]) ? conn_stats[s.ip] : null;
			push(devices, {
				sec: s.sec,
				mac: s.mac,
				ip: s.ip,
				ips: length(s.ip) > 0 ? [s.ip] : [],
				name: s.name,
				iface: is_cidr ? 'cidr' : '',
				online: is_cidr || (st !== null),
				manual: (length(s.mac) === 0),
				mode: s.mode,
				node: s.node,
				port_mode: s.port_mode,
				ports: s.ports,
				policy: s.policy,
				connections: st ? st.count : 0,
				upload: st ? st.up : 0,
				download: st ? st.down : 0
			});
		}
	}

	sort(devices, function(a, b) {
		if (a.manual !== b.manual) return a.manual ? 1 : -1;
		if (a.online !== b.online) return a.online ? -1 : 1;
		if ((a.mode !== 'default') !== (b.mode !== 'default')) return (a.mode !== 'default') ? -1 : 1;
		return (b.connections || 0) - (a.connections || 0);
	});

	let nodes = get_active_nodes();
	let node_tags = [];
	for (let n in nodes) {
		if (n && n.tag) push(node_tags, n.tag);
	}
	let feat = get_features();
	return {
		success: true,
		devices: devices,
		node_tags: node_tags,
		active_node: get_current_node(),
		disable_fakeip: feat.disable_fakeip
	};
};

export function save_device_policy(mac, ip, name, policy, mode_arg, node_arg, port_mode_arg, ports_arg, sec_arg) {
	let clean_mac = lc(trim('' + (mac || '')));
	let clean_ip = trim('' + (ip || ''));
	let clean_name = trim('' + (name || ''));
	let pol = trim('' + (policy || ''));
	let mode = lc(trim('' + (mode_arg || '')));
	let node = trim('' + (node_arg || ''));
	let port_mode = lc(trim('' + (port_mode_arg || 'all')));
	let ports = trim('' + (ports_arg || ''));

	if (length(mode) === 0) {
		if (pol === 'direct') mode = 'direct';
		else if (pol === 'block') mode = 'block';
		else if (pol === 'proxy') mode = 'global';
		else if (substr(pol, 0, 5) === 'node:') {
			mode = 'global';
			if (length(node) === 0) node = trim(substr(pol, 5));
		} else {
			mode = 'default';
		}
	}
	if (node === 'active' || node === 'default') node = '';

	if (length(clean_mac) > 0 && !match(clean_mac, /^[0-9a-f]{2}(:[0-9a-f]{2}){5}$/)) {
		return { success: false, error: 'Invalid MAC address' };
	}
	if (length(clean_ip) > 0 && !is_valid_ip_or_cidr(clean_ip)) {
		return { success: false, error: 'Invalid IP address or CIDR (e.g. 192.168.1.50 or 192.168.1.0/24)' };
	}
	if (length(clean_mac) === 0 && length(clean_ip) === 0) {
		return { success: false, error: 'Device MAC or IP/CIDR is required' };
	}
	if (mode !== 'default' && mode !== 'smart' && mode !== 'global' && mode !== 'direct' && mode !== 'block') {
		return { success: false, error: 'Invalid access control mode' };
	}
	if (port_mode !== 'all' && port_mode !== 'tcp_only' && port_mode !== 'udp_only' &&
		port_mode !== 'web_only' && port_mode !== 'only_ports' && port_mode !== 'bypass_ports') {
		return { success: false, error: 'Invalid port/protocol filter mode' };
	}
	if (mode !== 'default' && (port_mode === 'only_ports' || port_mode === 'bypass_ports')) {
		let pchk = parser.parse_device_ports_spec(ports);
		if (!pchk.ok) {
			return { success: false, error: pchk.error };
		}
		if (length(pchk.ports) === 0 && length(pchk.ranges) === 0) {
			return { success: false, error: 'Please enter at least one port or range (e.g. 80,443,8000-8100)' };
		}
	}

	let sec_raw = trim('' + (sec_arg || ''));
	let id_base = (length(clean_mac) > 0) ? clean_mac : clean_ip;
	let sec = (length(sec_raw) > 0 && match(sec_raw, /^(dev|acl)_[A-Za-z0-9_]+$/))
		? sec_raw
		: ('dev_' + replace(id_base, /[^A-Za-z0-9]/g, '_'));
	let esc = util.sh_escape;

	let prev_cfg = util.read_file('/tmp/singbox/config.json');
	let prev_sec = null;
	try {
		let cur = uci.cursor();
		if (cur) prev_sec = cur.get_all('singbox', sec);
	} catch (e) {}

	if (mode === 'default') {
		util.exec_cmd("uci -q delete singbox." + sec + "; uci commit singbox");
	} else {
		let summary_pol = (length(node) > 0 && (mode === 'global' || mode === 'smart')) ? ('node:' + node) : mode;
		let ucmd = "uci set singbox." + sec + "=device; " +
			"uci set singbox." + sec + ".mac='" + esc(clean_mac) + "'; " +
			"uci set singbox." + sec + ".ip='" + esc(clean_ip) + "'; " +
			"uci set singbox." + sec + ".name='" + esc(clean_name) + "'; " +
			"uci set singbox." + sec + ".mode='" + esc(mode) + "'; " +
			"uci set singbox." + sec + ".node='" + esc(node) + "'; " +
			"uci set singbox." + sec + ".port_mode='" + esc(port_mode) + "'; " +
			"uci set singbox." + sec + ".ports='" + esc(ports) + "'; " +
			"uci set singbox." + sec + ".policy='" + esc(summary_pol) + "'; " +
			"uci commit singbox";
		util.exec_cmd(ucmd);
	}

	let feat = get_features();
	generate_active_config(feat.current_node);
	let chk = util.exec_cmd('/usr/bin/sing-box check -c /tmp/singbox/config.json && echo __SB_OK__');
	if (index(chk, '__SB_OK__') < 0) {
		if (type(prev_sec) === 'object') {
			let rb = "uci set singbox." + sec + "=device; " +
				"uci set singbox." + sec + ".mac='" + esc(prev_sec.mac || '') + "'; " +
				"uci set singbox." + sec + ".ip='" + esc(prev_sec.ip || '') + "'; " +
				"uci set singbox." + sec + ".name='" + esc(prev_sec.name || '') + "'; " +
				"uci set singbox." + sec + ".mode='" + esc(prev_sec.mode || '') + "'; " +
				"uci set singbox." + sec + ".node='" + esc(prev_sec.node || '') + "'; " +
				"uci set singbox." + sec + ".port_mode='" + esc(prev_sec.port_mode || 'all') + "'; " +
				"uci set singbox." + sec + ".ports='" + esc(prev_sec.ports || '') + "'; " +
				"uci set singbox." + sec + ".policy='" + esc(prev_sec.policy || 'default') + "'; uci commit singbox";
			util.exec_cmd(rb);
		} else {
			util.exec_cmd("uci -q delete singbox." + sec + "; uci commit singbox");
		}
		if (prev_cfg) util.write_file('/tmp/singbox/config.json', prev_cfg);
		return { success: false, error: trim(chk) || 'sing-box validation failed for Access Control rule' };
	}

	let st = get_service_status();
	let restarted = false;
	if (st.running) {
		let meta = get_clash_runtime_meta();
		let auth = clash_auth_flag(meta.secret);
		util.exec_cmd('curl -s --connect-timeout 2' + auth + '-X DELETE http://127.0.0.1:' + meta.port + '/connections 2>/dev/null');
		service_action('restart');
		restarted = true;
	}
	return { success: true, sec: sec, mode: mode, node: node, port_mode: port_mode, ports: ports, restarted: restarted };
};

export function delete_device_policy(mac, ip, sec) {
	return save_device_policy(mac, ip, '', 'default', 'default', '', 'all', '', sec);
};

export function get_core_info() {
	let ver = trim(util.exec_cmd('/usr/bin/sing-box version 2>/dev/null | head -n 1'));
	let arch = trim(util.exec_cmd('uname -m'));
	let os_ver = trim(util.exec_cmd('. /etc/openwrt_release 2>/dev/null; echo "$DISTRIB_DESCRIPTION"'));
	let app_ver = trim(util.read_file('/usr/share/singbox/VERSION') || '1.0.6');
	let mem_raw = util.read_file('/proc/meminfo') || '';
	let mem_total_mb = 0;
	let mem_avail_mb = 0;
	let mt = match(mem_raw, /MemTotal:\s*([0-9]+)\s*kB/);
	if (mt && mt[1]) mem_total_mb = int(int(mt[1]) / 1024);
	let ma = match(mem_raw, /MemAvailable:\s*([0-9]+)\s*kB/);
	if (ma && ma[1]) mem_avail_mb = int(int(ma[1]) / 1024);
	let df_kb = trim(util.exec_cmd("df -k /overlay 2>/dev/null | awk 'NR==2{print $4}'"));
	if (length(df_kb) === 0 || !match(df_kb, /^[0-9]+$/)) {
		df_kb = trim(util.exec_cmd("df -k / 2>/dev/null | awk 'NR==2{print $4}'"));
	}
	let flash_free_mb = match(df_kb, /^[0-9]+$/) ? int(int(df_kb) / 1024) : 0;
	let is_full_profile = util.file_exists('/etc/singbox/profile_raw.json');
	let caps = detect_core_capabilities();
	return {
		core_version: length(ver) > 0 ? ver : 'Sing-box Core Installed',
		arch: arch,
		os_release: length(os_ver) > 0 ? os_ver : 'OpenWrt 25.12.6',
		app_version: app_ver,
		mem_total_mb: mem_total_mb,
		mem_avail_mb: mem_avail_mb,
		flash_free_mb: flash_free_mb,
		is_low_ram: (mem_total_mb > 0 && mem_total_mb <= 512),
		is_full_profile: is_full_profile,
		clash_api_enabled: caps.clash_api,
		core_variant: caps.variant
	};
};

export function check_core_update() {
	let raw_info = get_core_info();
	let current_ver = raw_info.core_version;
	let cur_clean = current_ver;
	let m = match(current_ver, /([0-9]+\.[0-9]+\.[0-9]+)/);
	if (m && length(m) > 1) {
		cur_clean = m[1];
	}

	let st = get_service_status();
	let api_url = 'https://api.github.com/repos/SagerNet/sing-box/releases/latest';

	let try_api_fetch = function(use_proxy, url_target) {
		let pflag = use_proxy ? internal_proxy_curl_arg() : " --noproxy '*' ";
		let args = "-f -s -L --connect-timeout 6 --max-time 12" + pflag + "-H 'User-Agent: singbox-luci' '" + util.sh_escape(url_target) + "'";
		let resp = use_proxy ? util.exec_cmd('curl ' + args) : curl_direct_fetch(args, url_target);
		if (resp && length(trim(resp)) > 0) {
			try {
				let parsed = json(resp);
				if (type(parsed) === 'object' && (parsed.tag_name || parsed.message)) {
					return parsed;
				}
			} catch (e) {}
		}
		return null;
	};

	let release_obj = null;
	if (st.running) {
		release_obj = try_api_fetch(true, api_url);
	}
	if (!release_obj) {
		release_obj = try_api_fetch(false, api_url);
	}

	if (!release_obj) {
		return {
			current_version: cur_clean,
			latest_version: 'Unknown',
			has_update: false,
			error: 'Failed to contact GitHub API via both Proxy and Direct WAN'
		};
	}

	if (!release_obj.tag_name) {
		return {
			current_version: cur_clean,
			latest_version: 'Unknown',
			has_update: false,
			error: release_obj.message ? ('GitHub API: ' + release_obj.message) : 'Invalid release metadata from GitHub'
		};
	}

	let tag_name = release_obj.tag_name || '';
	let latest_clean = replace(tag_name, /^v/, '');
	let has_update = semver_gt(latest_clean, cur_clean);

	let panel_cur = raw_info.app_version || '1.0.6';
	let panel_api_url = 'https://api.github.com/repos/drostamani/Luci-app-Singbox/releases/latest';
	let panel_rel = null;
	if (st.running) {
		panel_rel = try_api_fetch(true, panel_api_url);
	}
	if (!panel_rel) {
		panel_rel = try_api_fetch(false, panel_api_url);
	}
	let panel_latest = (panel_rel && panel_rel.tag_name) ? ('' + panel_rel.tag_name) : '';
	let panel_latest_clean = replace(panel_latest, /^v/, '');
	let panel_has_update = (length(panel_latest_clean) > 0 && semver_gt(panel_latest_clean, panel_cur));
	let panel_url = (panel_rel && panel_rel.html_url) ? ('' + panel_rel.html_url) : 'https://github.com/drostamani/Luci-app-Singbox/releases';

	return {
		current_version: cur_clean,
		latest_version: tag_name,
		has_update: has_update,
		release_notes: release_obj.body || '',
		html_url: release_obj.html_url || 'https://github.com/SagerNet/sing-box/releases',
		panel_current_version: panel_cur,
		panel_latest_version: length(panel_latest) > 0 ? panel_latest : 'Unknown',
		panel_has_update: panel_has_update,
		panel_url: panel_url
	};
};

export function get_upgrade_status() {
	let raw = util.read_file('/tmp/sb_upgrade_state.json');
	if (!raw || length(trim(raw)) === 0) {
		return { state: 'idle' };
	}
	let obj = null;
	try {
		obj = json(raw);
	} catch (e) {
		return { state: 'idle' };
	}
	if (type(obj) !== 'object') return { state: 'idle' };

	if (obj.state === 'running') {
		let alive = trim(util.exec_cmd("PID=$(cat /tmp/sb_upgrade.pid 2>/dev/null); [ -n \"$PID\" ] && kill -0 \"$PID\" 2>/dev/null && echo ALIVE"));
		if (alive !== 'ALIVE') {
			let log_tail = trim(util.exec_cmd("tail -n 6 /tmp/sb_upgrade.log 2>/dev/null"));
			let err_obj = {
				state: 'error',
				success: false,
				error: length(log_tail) > 0 ? log_tail : 'Upgrade worker exited unexpectedly'
			};
			util.write_json('/tmp/sb_upgrade_state.json', err_obj);
			return err_obj;
		}
	}
	return obj;
};

export function upgrade_core(target_tag) {
	let cur_st = get_upgrade_status();
	if (cur_st.state === 'running') {
		if (cur_st.kind === 'panel') {
			return {
				success: false,
				busy: true,
				error: 'A LuCI panel upgrade is currently running. Please wait for it to finish.'
			};
		}
		return {
			success: true,
			started: true,
			already_running: true,
			kind: 'core',
			version: cur_st.version || ''
		};
	}

	let tag = trim('' + (target_tag || ''));
	if (length(tag) > 0 && match(tag, /^v?[0-9]+\.[0-9]+\.[0-9]+([\-+.][A-Za-z0-9.]+)?$/)) {
		if (substr(tag, 0, 1) !== 'v') tag = 'v' + tag;
	} else {
		let check = check_core_update();
		if (!check.latest_version || check.latest_version === 'Unknown') {
			return { success: false, error: check.error || 'Could not resolve latest release version from GitHub' };
		}
		tag = check.latest_version;
	}

	let ver = replace(tag, /^v/, '');
	let uname_m = trim(util.exec_cmd('uname -m'));
	let arch_suffix = 'linux-amd64-musl';
	if (uname_m === 'x86_64') {
		arch_suffix = 'linux-amd64-musl';
	} else if (uname_m === 'aarch64' || uname_m === 'arm64') {
		arch_suffix = 'linux-arm64-musl';
	} else if (index(uname_m, 'armv7') >= 0 || index(uname_m, 'armhf') >= 0) {
		arch_suffix = 'linux-armv7-musl';
	} else if (index(uname_m, 'armv6') >= 0) {
		arch_suffix = 'linux-armv6';
	} else if (index(uname_m, 'mips64el') >= 0 || index(uname_m, 'mips64le') >= 0) {
		arch_suffix = 'linux-mips64le-softfloat';
	} else if (index(uname_m, 'mips64') >= 0) {
		arch_suffix = 'linux-mips64-softfloat';
	} else if (index(uname_m, 'mipsel') >= 0 || index(uname_m, 'mipsle') >= 0) {
		arch_suffix = 'linux-mipsle-softfloat-musl';
	} else if (index(uname_m, 'mips') >= 0) {
		arch_suffix = 'linux-mips-softfloat';
	} else if (index(uname_m, 'riscv64') >= 0) {
		arch_suffix = 'linux-riscv64-musl';
	} else if (index(uname_m, 'i386') >= 0 || index(uname_m, 'i686') >= 0) {
		arch_suffix = 'linux-386-musl';
	}

	let st = get_service_status();
	let asset_name = 'sing-box-' + ver + '-' + arch_suffix + '.tar.gz';
	let url = 'https://github.com/SagerNet/sing-box/releases/download/' + tag + '/' + asset_name;

	let resolve_expected_sha256 = function() {
		let rel_api = 'https://api.github.com/repos/SagerNet/sing-box/releases/tags/' + tag;
		let fetch_rel = function(use_proxy) {
			let pflag = use_proxy ? internal_proxy_curl_arg() : " --noproxy '*' ";
			let args = "-f -s -L --connect-timeout 6 --max-time 15" + pflag + "-H 'User-Agent: singbox-luci' '" + util.sh_escape(rel_api) + "'";
			let resp = use_proxy ? util.exec_cmd('curl ' + args) : curl_direct_fetch(args, rel_api);
			if (!resp || length(trim(resp)) === 0) return null;
			try {
				let obj = json(resp);
				if (type(obj) === 'object' && type(obj.assets) === 'array') return obj;
			} catch (e) {}
			return null;
		};
		let rel_obj = st.running ? fetch_rel(true) : null;
		if (!rel_obj) rel_obj = fetch_rel(false);
		if (!rel_obj) return '';

		let sum_url = '';
		for (let a in rel_obj.assets) {
			if (!a || !a.name) continue;
			if (a.name === asset_name && a.digest) {
				let m = match('' + a.digest, /^sha256:([a-fA-F0-9]{64})$/);
				if (m && m[1]) return lc(m[1]);
			}
			if ((a.name === 'checksums.txt' || a.name === asset_name + '.sha256') && a.browser_download_url) {
				sum_url = '' + a.browser_download_url;
			}
		}
		if (length(sum_url) > 0 && index(sum_url, 'https://github.com/') === 0) {
			let fetch_txt = function(use_proxy) {
				let pflag = use_proxy ? internal_proxy_curl_arg() : " --noproxy '*' ";
				let args = "-f -s -L --connect-timeout 6 --max-time 15" + pflag + "'" + util.sh_escape(sum_url) + "'";
				return use_proxy ? util.exec_cmd('curl ' + args) : curl_direct_fetch(args, sum_url);
			};
			let txt = st.running ? fetch_txt(true) : '';
			if (!txt || length(trim(txt)) === 0) txt = fetch_txt(false);
			if (txt) {
				for (let line in split(txt, '\n')) {
					let m = match(trim(line), /^([a-fA-F0-9]{64})\s+\*?(.+)$/);
					if (m && m[1] && (trim(m[2]) === asset_name || length(split(txt, '\n')) === 1)) {
						return lc(m[1]);
					}
				}
			}
		}
		return '';
	};

	let expected_sha256 = resolve_expected_sha256();
	if (!match(expected_sha256, /^[a-f0-9]{64}$/)) {
		return { success: false, error: 'Failed to retrieve official SHA256 checksum from GitHub Releases' };
	}

	util.write_json('/tmp/sb_upgrade_state.json', {
		state: 'running',
		kind: 'core',
		step: 'downloading',
		version: tag,
		message: 'Downloading Sing-box ' + tag + ' (' + arch_suffix + ')...'
	});

	let write_state_sh = "write_state() { printf '{\"state\":\"%s\",\"kind\":\"core\",\"step\":\"%s\",\"version\":\"%s\",\"success\":%s,\"new_version\":\"%s\",\"error\":\"%s\"}\\n' \"$1\" \"$2\" \"$3\" \"$4\" \"$5\" \"$6\" > /tmp/sb_upgrade_state.json.tmp && mv -f /tmp/sb_upgrade_state.json.tmp /tmp/sb_upgrade_state.json; }\n";
	let wan_dns = detect_wan_dns();
	let px_flag_sh = internal_proxy_curl_arg();
	let script = "#!/bin/sh\n" +
		"echo $$ > /tmp/sb_upgrade.pid\n" +
		"TAG='" + util.sh_escape(tag) + "'\n" +
		"URL='" + util.sh_escape(url) + "'\n" +
		"EXPECTED_SHA256='" + util.sh_escape(expected_sha256) + "'\n" +
		"WAN_DNS='" + util.sh_escape(wan_dns) + "'\n" +
		"CURL_BIN=$(command -v curl 2>/dev/null || echo /usr/bin/curl)\n" +
		"direct_dl() {\n" +
		"  local u=\"$1\" extra=\"$2\" h ip\n" +
		"  h=$(printf '%s' \"$u\" | sed -E 's#^https?://([^/:]+).*#\\1#')\n" +
		"  if [ -n \"$h\" ] && [ -n \"$WAN_DNS\" ]; then\n" +
		"    ip=$(if command -v start-stop-daemon >/dev/null 2>&1 && id -u nobody >/dev/null 2>&1; then start-stop-daemon -S -q -c nobody -x /bin/sh -- -c \"nslookup '$h' '$WAN_DNS' 2>/dev/null\"; else nslookup \"$h\" \"$WAN_DNS\" 2>/dev/null; fi | awk '/^Address:[[:space:]]*[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+$/{a=$2; if(a!=wd && a!~/^127\\./ && a!~/^198\\.1[89]\\./){print a; exit}}' wd=\"$WAN_DNS\")\n" +
		"  fi\n" +
		"  if command -v start-stop-daemon >/dev/null 2>&1 && id -u nobody >/dev/null 2>&1; then\n" +
		"    if [ -n \"$ip\" ]; then\n" +
		"      start-stop-daemon -S -q -c nobody -x \"$CURL_BIN\" -- $extra -f -s -L --connect-timeout 10 --max-time 120 --noproxy '*' --resolve \"${h}:443:${ip}\" \"$u\" > /tmp/sb_upgrade/sing-box.tar.gz.part && mv -f /tmp/sb_upgrade/sing-box.tar.gz.part /tmp/sb_upgrade/sing-box.tar.gz\n" +
		"    else\n" +
		"      start-stop-daemon -S -q -c nobody -x \"$CURL_BIN\" -- $extra -f -s -L --connect-timeout 10 --max-time 120 --noproxy '*' \"$u\" > /tmp/sb_upgrade/sing-box.tar.gz.part && mv -f /tmp/sb_upgrade/sing-box.tar.gz.part /tmp/sb_upgrade/sing-box.tar.gz\n" +
		"    fi\n" +
		"  else\n" +
		"    if [ -n \"$ip\" ]; then\n" +
		"      curl $extra -f -s -L --connect-timeout 10 --max-time 120 --noproxy '*' --resolve \"${h}:443:${ip}\" -o /tmp/sb_upgrade/sing-box.tar.gz \"$u\"\n" +
		"    else\n" +
		"      curl $extra -f -s -L --connect-timeout 10 --max-time 120 --noproxy '*' -o /tmp/sb_upgrade/sing-box.tar.gz \"$u\"\n" +
		"    fi\n" +
		"  fi\n" +
		"}\n" +
		write_state_sh +
		"rm -rf /tmp/sb_upgrade && mkdir -p /tmp/sb_upgrade\n" +
		"DL_OK=0\n" +
		(st.running ? "if curl -f -s -L --connect-timeout 10 --max-time 120" + px_flag_sh + "-o /tmp/sb_upgrade/sing-box.tar.gz \"$URL\"; then DL_OK=1; fi\n" : "") +
		"if [ \"$DL_OK\" -eq 0 ] && direct_dl \"$URL\" ''; then DL_OK=1; fi\n" +
		"if [ \"$DL_OK\" -eq 0 ] && direct_dl \"$URL\" '-4'; then DL_OK=1; fi\n" +
		"if [ \"$DL_OK\" -eq 0 ] || [ ! -s /tmp/sb_upgrade/sing-box.tar.gz ]; then\n" +
		"  rm -rf /tmp/sb_upgrade /tmp/sb_upgrade.pid\n" +
		"  write_state error download \"$TAG\" false '' 'Download failed from GitHub Releases'\n" +
		"  exit 1\n" +
		"fi\n" +
		"write_state running verifying \"$TAG\" false '' ''\n" +
		"ACTUAL_SHA256=$(sha256sum /tmp/sb_upgrade/sing-box.tar.gz 2>/dev/null | awk '{print tolower($1)}')\n" +
		"if [ -z \"$ACTUAL_SHA256\" ] || [ \"$ACTUAL_SHA256\" != \"$EXPECTED_SHA256\" ]; then\n" +
		"  rm -rf /tmp/sb_upgrade /tmp/sb_upgrade.pid\n" +
		"  write_state error verify \"$TAG\" false '' 'SHA256 checksum verification failed'\n" +
		"  exit 1\n" +
		"fi\n" +
		"if ! tar -xzf /tmp/sb_upgrade/sing-box.tar.gz -C /tmp/sb_upgrade; then\n" +
		"  rm -rf /tmp/sb_upgrade /tmp/sb_upgrade.pid\n" +
		"  write_state error extract \"$TAG\" false '' 'Corrupt archive or insufficient /tmp space'\n" +
		"  exit 1\n" +
		"fi\n" +
		"NEW_BIN=$(find /tmp/sb_upgrade -name sing-box -type f | head -n 1)\n" +
		"if [ -z \"$NEW_BIN\" ] || ! chmod +x \"$NEW_BIN\" || ! \"$NEW_BIN\" version >/dev/null 2>&1; then\n" +
		"  rm -rf /tmp/sb_upgrade /tmp/sb_upgrade.pid\n" +
		"  write_state error verify \"$TAG\" false '' 'Extracted sing-box binary is incompatible with this CPU'\n" +
		"  exit 1\n" +
		"fi\n" +
		"if [ -f /tmp/singbox/config.json ] && ! \"$NEW_BIN\" check -c /tmp/singbox/config.json >/dev/null 2>&1; then\n" +
		"  rm -rf /tmp/sb_upgrade /tmp/sb_upgrade.pid\n" +
		"  write_state error check \"$TAG\" false '' 'New core rejected existing config.json schema'\n" +
		"  exit 1\n" +
		"fi\n" +
		"write_state running restarting \"$TAG\" false '' ''\n" +
		"NEW_SZ_KB=$(wc -c < \"$NEW_BIN\" 2>/dev/null | awk '{printf \"%d\", $1/1024}')\n" +
		"FREE_OVL_KB=$(df -Pk /overlay 2>/dev/null | awk 'NR==2{print $4}')\n" +
		"[ -z \"$FREE_OVL_KB\" ] && FREE_OVL_KB=$(df -Pk /usr/bin 2>/dev/null | awk 'NR==2{print $4}')\n" +
		"if [ -n \"$FREE_OVL_KB\" ] && [ -n \"$NEW_SZ_KB\" ] && [ \"$FREE_OVL_KB\" -gt 0 ] && [ \"$FREE_OVL_KB\" -lt $((NEW_SZ_KB + 4096)) ]; then\n" +
		"  rm -rf /tmp/sb_upgrade /tmp/sb_upgrade.pid\n" +
		"  write_state error space \"$TAG\" false '' 'Insufficient flash space for new sing-box binary'\n" +
		"  exit 1\n" +
		"fi\n" +
		"cp /usr/bin/sing-box /tmp/sing-box.bak 2>/dev/null || true\n" +
		"/etc/init.d/singbox stop >/dev/null 2>&1 || true\n" +
		"if cp \"$NEW_BIN\" /usr/bin/sing-box.new && chmod 755 /usr/bin/sing-box.new && mv -f /usr/bin/sing-box.new /usr/bin/sing-box; then\n" +
		"  /etc/init.d/singbox start >/dev/null 2>&1\n" +
		"  sleep 2\n" +
		"  if ! pgrep -f '/tmp/singbox/config.json' >/dev/null 2>&1 && [ -f /tmp/sing-box.bak ]; then\n" +
		"    cp /tmp/sing-box.bak /usr/bin/sing-box.new && chmod 755 /usr/bin/sing-box.new && mv -f /usr/bin/sing-box.new /usr/bin/sing-box\n" +
		"    /etc/init.d/singbox start >/dev/null 2>&1\n" +
		"    rm -rf /tmp/sb_upgrade /tmp/sb_upgrade.pid\n" +
		"    write_state error start \"$TAG\" false '' 'New binary failed to stay running; previous binary restored'\n" +
		"    exit 1\n" +
		"  fi\n" +
		"  rm -f /tmp/sing-box.bak\n" +
		"  conntrack -F >/dev/null 2>&1 || true\n" +
		"  killall -HUP dnsmasq >/dev/null 2>&1 || /etc/init.d/dnsmasq restart >/dev/null 2>&1 || true\n" +
		"  NEW_VER=$(/usr/bin/sing-box version 2>/dev/null | head -n 1 | tr '\"' ' ')\n" +
		"  rm -rf /tmp/sb_upgrade /tmp/sb_upgrade.pid\n" +
		"  write_state done finished \"$TAG\" true \"$NEW_VER\" ''\n" +
		"else\n" +
		"  rm -f /usr/bin/sing-box.new 2>/dev/null || true\n" +
		"  [ -f /tmp/sing-box.bak ] && mv -f /tmp/sing-box.bak /usr/bin/sing-box 2>/dev/null || true\n" +
		"  /etc/init.d/singbox start >/dev/null 2>&1 || true\n" +
		"  rm -rf /tmp/sb_upgrade /tmp/sb_upgrade.pid\n" +
		"  write_state error swap \"$TAG\" false '' 'Failed writing /usr/bin/sing-box (low flash space?)'\n" +
		"  exit 1\n" +
		"fi\n";

	util.write_file('/tmp/sb_do_upgrade.sh', script);
	util.exec_cmd('chmod 755 /tmp/sb_do_upgrade.sh; (sh /tmp/sb_do_upgrade.sh >/tmp/sb_upgrade.log 2>&1 </dev/null &)');

	return {
		success: true,
		started: true,
		kind: 'core',
		version: tag
	};
};

export function upgrade_panel(target_tag) {
	let cur_st = get_upgrade_status();
	if (cur_st.state === 'running') {
		if (cur_st.kind === 'core') {
			return {
				success: false,
				busy: true,
				error: 'A Sing-box core upgrade is currently running. Please wait for it to finish.'
			};
		}
		return {
			success: true,
			started: true,
			already_running: true,
			kind: 'panel',
			version: cur_st.version || ''
		};
	}

	let tag = trim('' + (target_tag || ''));
	if (length(tag) > 0 && match(tag, /^v?[0-9]+\.[0-9]+\.[0-9]+([\-+.][A-Za-z0-9.]+)?$/)) {
		if (substr(tag, 0, 1) !== 'v') tag = 'v' + tag;
	} else {
		let check = check_core_update();
		if (!check.panel_latest_version || check.panel_latest_version === 'Unknown') {
			return { success: false, error: check.error || 'Could not resolve latest panel release version from GitHub' };
		}
		tag = check.panel_latest_version;
		if (substr(tag, 0, 1) !== 'v') tag = 'v' + tag;
	}

	let st = get_service_status();
	let rel_base = 'https://github.com/drostamani/Luci-app-Singbox/releases/download/' + tag;
	let tar_url = rel_base + '/luci-app-singbox.tar.gz';
	let sum_url = rel_base + '/SHA256SUMS';

	util.write_json('/tmp/sb_upgrade_state.json', {
		state: 'running',
		kind: 'panel',
		step: 'downloading',
		version: tag,
		message: 'Downloading LuCI Panel ' + tag + '...'
	});

	let write_state_sh = "write_state() { printf '{\"state\":\"%s\",\"kind\":\"panel\",\"step\":\"%s\",\"version\":\"%s\",\"success\":%s,\"new_version\":\"%s\",\"error\":\"%s\"}\\n' \"$1\" \"$2\" \"$3\" \"$4\" \"$5\" \"$6\" > /tmp/sb_upgrade_state.json.tmp && mv -f /tmp/sb_upgrade_state.json.tmp /tmp/sb_upgrade_state.json; }\n";
	let wan_dns = detect_wan_dns();
	let px_flag_sh = internal_proxy_curl_arg();
	let script = "#!/bin/sh\n" +
		"echo $$ > /tmp/sb_upgrade.pid\n" +
		"TAG='" + util.sh_escape(tag) + "'\n" +
		"TAR_URL='" + util.sh_escape(tar_url) + "'\n" +
		"SUM_URL='" + util.sh_escape(sum_url) + "'\n" +
		"WAN_DNS='" + util.sh_escape(wan_dns) + "'\n" +
		"CURL_BIN=$(command -v curl 2>/dev/null || echo /usr/bin/curl)\n" +
		"run_with_timeout() {\n" +
		"  local _tmo=\"$1\" _cpid _elapsed=0\n" +
		"  shift\n" +
		"  \"$@\" </dev/null >/dev/null 2>&1 &\n" +
		"  _cpid=$!\n" +
		"  while kill -0 \"$_cpid\" 2>/dev/null; do\n" +
		"    if [ \"$_elapsed\" -ge \"$_tmo\" ]; then\n" +
		"      kill -TERM \"$_cpid\" 2>/dev/null || true\n" +
		"      sleep 1\n" +
		"      kill -KILL \"$_cpid\" 2>/dev/null || true\n" +
		"      wait \"$_cpid\" 2>/dev/null || true\n" +
		"      return 124\n" +
		"    fi\n" +
		"    sleep 1\n" +
		"    _elapsed=$((_elapsed + 1))\n" +
		"  done\n" +
		"  wait \"$_cpid\" 2>/dev/null || true\n" +
		"  return 0\n" +
		"}\n" +
		"direct_dl() {\n" +
		"  local u=\"$1\" dest=\"$2\" extra=\"$3\" h ip\n" +
		"  h=$(printf '%s' \"$u\" | sed -E 's#^https?://([^/:]+).*#\\1#')\n" +
		"  if [ -n \"$h\" ] && [ -n \"$WAN_DNS\" ]; then\n" +
		"    ip=$(if command -v start-stop-daemon >/dev/null 2>&1 && id -u nobody >/dev/null 2>&1; then start-stop-daemon -S -q -c nobody -x /bin/sh -- -c \"nslookup '$h' '$WAN_DNS' 2>/dev/null\"; else nslookup \"$h\" \"$WAN_DNS\" 2>/dev/null; fi | awk '/^Address:[[:space:]]*[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+$/{a=$2; if(a!=wd && a!~/^127\\./ && a!~/^198\\.1[89]\\./){print a; exit}}' wd=\"$WAN_DNS\")\n" +
		"  fi\n" +
		"  if command -v start-stop-daemon >/dev/null 2>&1 && id -u nobody >/dev/null 2>&1; then\n" +
		"    if [ -n \"$ip\" ]; then\n" +
		"      start-stop-daemon -S -q -c nobody -x \"$CURL_BIN\" -- $extra -f -s -L --connect-timeout 10 --max-time 120 --noproxy '*' --resolve \"${h}:443:${ip}\" \"$u\" > \"${dest}.part\" && mv -f \"${dest}.part\" \"$dest\"\n" +
		"    else\n" +
		"      start-stop-daemon -S -q -c nobody -x \"$CURL_BIN\" -- $extra -f -s -L --connect-timeout 10 --max-time 120 --noproxy '*' \"$u\" > \"${dest}.part\" && mv -f \"${dest}.part\" \"$dest\"\n" +
		"    fi\n" +
		"  else\n" +
		"    if [ -n \"$ip\" ]; then\n" +
		"      curl $extra -f -s -L --connect-timeout 10 --max-time 120 --noproxy '*' --resolve \"${h}:443:${ip}\" -o \"$dest\" \"$u\"\n" +
		"    else\n" +
		"      curl $extra -f -s -L --connect-timeout 10 --max-time 120 --noproxy '*' -o \"$dest\" \"$u\"\n" +
		"    fi\n" +
		"  fi\n" +
		"}\n" +
		"dl_file() {\n" +
		"  local u=\"$1\" dest=\"$2\"\n" +
		(st.running ? "  if curl -f -s -L --connect-timeout 10 --max-time 120" + px_flag_sh + "-o \"$dest\" \"$u\"; then [ -s \"$dest\" ] && return 0; fi\n" : "") +
		"  if direct_dl \"$u\" \"$dest\" ''; then [ -s \"$dest\" ] && return 0; fi\n" +
		"  if direct_dl \"$u\" \"$dest\" '-4'; then [ -s \"$dest\" ] && return 0; fi\n" +
		"  return 1\n" +
		"}\n" +
		write_state_sh +
		"rm -rf /tmp/sb_panel_upgrade && mkdir -p /tmp/sb_panel_upgrade\n" +
		"if ! dl_file \"$TAR_URL\" /tmp/sb_panel_upgrade/luci-app-singbox.tar.gz || ! dl_file \"$SUM_URL\" /tmp/sb_panel_upgrade/SHA256SUMS; then\n" +
		"  rm -rf /tmp/sb_panel_upgrade /tmp/sb_upgrade.pid\n" +
		"  write_state error download \"$TAG\" false '' 'Failed to download LuCI panel archive or SHA256SUMS from GitHub Releases'\n" +
		"  exit 1\n" +
		"fi\n" +
		"write_state running verifying \"$TAG\" false '' ''\n" +
		"EXPECTED_SHA256=$(awk '$2==\"luci-app-singbox.tar.gz\" || $2==\"*luci-app-singbox.tar.gz\" {print tolower($1); exit}' /tmp/sb_panel_upgrade/SHA256SUMS)\n" +
		"ACTUAL_SHA256=$(sha256sum /tmp/sb_panel_upgrade/luci-app-singbox.tar.gz 2>/dev/null | awk '{print tolower($1)}')\n" +
		"if [ -z \"$EXPECTED_SHA256\" ] || [ -z \"$ACTUAL_SHA256\" ] || [ \"$ACTUAL_SHA256\" != \"$EXPECTED_SHA256\" ]; then\n" +
		"  rm -rf /tmp/sb_panel_upgrade /tmp/sb_upgrade.pid\n" +
		"  write_state error verify \"$TAG\" false '' 'Panel archive SHA256 verification failed'\n" +
		"  exit 1\n" +
		"fi\n" +
		"if ! tar -tzf /tmp/sb_panel_upgrade/luci-app-singbox.tar.gz >/dev/null 2>&1 || ! tar -xzf /tmp/sb_panel_upgrade/luci-app-singbox.tar.gz -C /tmp/sb_panel_upgrade; then\n" +
		"  rm -rf /tmp/sb_panel_upgrade /tmp/sb_upgrade.pid\n" +
		"  write_state error extract \"$TAG\" false '' 'Corrupt panel archive or insufficient /tmp space'\n" +
		"  exit 1\n" +
		"fi\n" +
		"APP_DIR=$(find /tmp/sb_panel_upgrade -maxdepth 1 -type d -name 'luci-app-singbox_*_all' | head -n 1)\n" +
		"if [ -z \"$APP_DIR\" ] || [ ! -f \"$APP_DIR/install.sh\" ]; then\n" +
		"  rm -rf /tmp/sb_panel_upgrade /tmp/sb_upgrade.pid\n" +
		"  write_state error verify \"$TAG\" false '' 'Extracted panel archive is missing install.sh'\n" +
		"  exit 1\n" +
		"fi\n" +
		"FREE_OVL_KB=$(df -Pk /overlay 2>/dev/null | awk 'NR==2{print $4}')\n" +
		"[ -z \"$FREE_OVL_KB\" ] && FREE_OVL_KB=$(df -Pk / 2>/dev/null | awk 'NR==2{print $4}')\n" +
		"if [ -n \"$FREE_OVL_KB\" ] && [ \"$FREE_OVL_KB\" -gt 0 ] && [ \"$FREE_OVL_KB\" -lt 2048 ]; then\n" +
		"  rm -rf /tmp/sb_panel_upgrade /tmp/sb_upgrade.pid\n" +
		"  write_state error space \"$TAG\" false '' 'Insufficient flash space for panel upgrade'\n" +
		"  exit 1\n" +
		"fi\n" +
		"write_state running installing \"$TAG\" false '' ''\n" +
		"if [ -x /etc/init.d/singbox ]; then\n" +
		"  run_with_timeout 15 /etc/init.d/singbox stop || true\n" +
		"fi\n" +
		"killall sing-box >/dev/null 2>&1 || true\n" +
		"rm -rf /tmp/luci-indexcache* /tmp/luci-modulecache /var/run/singbox_ready.pid /var/run/singbox_start_ts 2>/dev/null || true\n" +
		"if ! (cd \"$APP_DIR\" && SB_INAPP_UPGRADE=1 sh install.sh); then\n" +
		"  [ \"$(uci -q get singbox.main.enabled 2>/dev/null)\" = \"1\" ] && /etc/init.d/singbox start >/dev/null 2>&1 || true\n" +
		"  rm -rf /tmp/sb_panel_upgrade /tmp/sb_upgrade.pid\n" +
		"  write_state error install \"$TAG\" false '' 'Panel install.sh failed; see /tmp/sb_upgrade.log'\n" +
		"  exit 1\n" +
		"fi\n" +
		"NEW_VER=$(cat /usr/share/singbox/VERSION 2>/dev/null | tr -d '\\r\\n\" ')\n" +
		"[ -n \"$NEW_VER\" ] && NEW_VER=\"v${NEW_VER}\" || NEW_VER=\"$TAG\"\n" +
		"rm -rf /tmp/sb_panel_upgrade /tmp/sb_upgrade.pid\n" +
		"write_state done finished \"$TAG\" true \"$NEW_VER\" ''\n" +
		"(sleep 2; /etc/init.d/rpcd restart >/dev/null 2>&1 || /etc/init.d/rpcd reload >/dev/null 2>&1 || true; /etc/init.d/uhttpd restart >/dev/null 2>&1 || true) </dev/null >/dev/null 2>&1 &\n";

	util.write_file('/tmp/sb_do_panel_upgrade.sh', script);
	util.exec_cmd('chmod 755 /tmp/sb_do_panel_upgrade.sh; (sh /tmp/sb_do_panel_upgrade.sh >/tmp/sb_upgrade.log 2>&1 </dev/null &)');

	return {
		success: true,
		started: true,
		kind: 'panel',
		version: tag
	};
};

export function clear_cache() {
	let meta = get_clash_runtime_meta();
	let auth = clash_auth_flag(meta.secret);
	util.exec_cmd('curl -s --connect-timeout 2' + auth + '-X DELETE http://127.0.0.1:' + meta.port + '/connections 2>/dev/null; curl -s --connect-timeout 2' + auth + '-X POST http://127.0.0.1:' + meta.port + '/dns/flush 2>/dev/null');

	// Rebind QUIC/UDP outbound sockets cleanly when running so shaped 5-tuples reset, then flush DNS & conntrack
	let st = get_service_status();
	if (st.running) {
		util.exec_cmd('/etc/init.d/singbox stop >/dev/null 2>&1 || true; rm -f /tmp/singbox_cache.db');
		service_action('start');
	} else {
		util.exec_cmd('rm -f /tmp/singbox_cache.db');
	}
	flush_network_caches();

	return {
		success: true,
		message: 'DNS, sockets & connection caches flushed cleanly'
	};
};

export function test_nat(server, route_type) {
	let raw_server = trim('' + (server || ''));
	let target = (length(raw_server) > 0) ? raw_server : 'stun.miwifi.com:3478';
	let mode = (route_type === 'direct') ? 'direct' : 'proxy';
	if (!util.is_safe_host_port(target)) {
		return { success: false, server: target, route_type: mode, error: 'Invalid STUN server address' };
	}

	let cmd = '';
	if (mode === 'proxy') {
		let pcfg = get_proxy_settings();
		let socks_ob = { type: 'socks', tag: 'proxy', server: '127.0.0.1', server_port: pcfg.mixed_port };
		if (length(pcfg.mixed_user) > 0) {
			socks_ob.username = pcfg.mixed_user;
			socks_ob.password = pcfg.mixed_pass;
		}
		let proxy_conf = sprintf('%J', { outbounds: [socks_ob] });
		util.write_file('/tmp/stun_proxy.json', proxy_conf);
		cmd = "/usr/bin/sing-box tools stun -c /tmp/stun_proxy.json -o proxy --server='" + util.sh_escape(target) + "' 2>&1";
	} else {
		let stun_target = target;
		let mp = match(stun_target, /^([A-Za-z0-9.-]+):([0-9]+)$/);
		let stun_host = (mp && length(mp) > 2) ? mp[1] : stun_target;
		let stun_ip = resolve_wan_ip(stun_host);
		if (length(stun_ip) > 0 && util.is_safe_host(stun_ip)) {
			stun_target = (mp && length(mp) > 2) ? (stun_ip + ':' + mp[2]) : stun_ip;
		}
		let direct_conf = '{"outbounds":[{"type":"direct","tag":"direct"}]}';
		util.write_file('/tmp/stun_direct.json', direct_conf);
		util.exec_cmd('chmod 644 /tmp/stun_direct.json 2>/dev/null || true');
		cmd = direct_cmd("/usr/bin/sing-box tools stun -c /tmp/stun_direct.json -o direct --server='" + util.sh_escape(stun_target) + "' 2>&1");
	}
	let out = util.exec_cmd(cmd);
	if (!out) return { success: false, error: 'No output from stun client' };

	let ext_addr = '';
	let lat = '';
	let mapping = 'Unknown';
	let filtering = 'Unknown';

	let m_addr = match(out, /External Address:\s*([0-9a-fA-F.:]+)/);
	if (m_addr && length(m_addr) > 1) ext_addr = m_addr[1];

	let m_lat = match(out, /Latency:\s*([0-9]+\s*ms)/);
	if (m_lat && length(m_lat) > 1) lat = m_lat[1];

	let m_map = match(out, /NAT Mapping:\s*([^\r\n]+)/);
	if (m_map && length(m_map) > 1) mapping = trim(m_map[1]);

	let m_filt = match(out, /NAT Filtering:\s*([^\r\n]+)/);
	if (m_filt && length(m_filt) > 1) filtering = trim(m_filt[1]);

	let not_supported = index(out, 'not supported by server') >= 0;

	let nat_type = 'Unknown NAT';
	if (mapping === 'Endpoint Independent' && filtering === 'Endpoint Independent') {
		nat_type = 'Full Cone (NAT 1)';
	} else if (mapping === 'Endpoint Independent' && index(filtering, 'Address') >= 0 && index(filtering, 'Port') < 0) {
		nat_type = 'Restricted Cone (NAT 2)';
	} else if (mapping === 'Endpoint Independent' && index(filtering, 'Port') >= 0) {
		nat_type = 'Port Restricted Cone (NAT 3)';
	} else if (index(mapping, 'Address and Port') >= 0 || index(out, 'Symmetric') >= 0) {
		nat_type = 'Symmetric NAT (NAT 4)';
	} else if (not_supported) {
		nat_type = 'RFC 5389 Binding (External IP Only)';
		mapping = 'Not supported by server';
		filtering = 'Not supported by server';
	} else if (filtering === 'Endpoint Independent' || (mapping === 'Endpoint Independent' && filtering === 'Unknown')) {
		nat_type = 'Full Cone (NAT 1) / Open';
	} else if (length(ext_addr) > 0) {
		nat_type = 'Open / Cone NAT';
	} else {
		nat_type = 'Blocked / UDP Timeout';
	}

	let err_msg = null;
	if (!ext_addr || length(ext_addr) === 0) {
		if (index(out, 'i/o timeout') >= 0 || index(out, 'connection refused') >= 0) {
			if (mode === 'proxy') {
				err_msg = 'Connection timed out through proxy tunnel. Ensure Sing-box is running and your active outbound supports UDP relay.';
			} else {
				err_msg = 'Connection timed out. Direct UDP traffic to ' + target + ' is dropped or blocked by your ISP firewall (TIC).';
			}
		} else if (index(out, 'lookup failed') >= 0 || index(out, 'NXDOMAIN') >= 0) {
			err_msg = 'DNS resolution failed for STUN server ' + target;
		} else {
			err_msg = 'STUN probe failed. Server did not respond to UDP request.';
		}
	}

	return {
		success: length(ext_addr) > 0,
		server: target,
		route_type: mode,
		external_address: ext_addr,
		latency: lat,
		mapping: mapping,
		filtering: filtering,
		nat_type: nat_type,
		not_supported: not_supported,
		error: err_msg,
		raw: out
	};
};

function normalize_update_route(route_val) {
	let r = trim(route_val || '');
	if (r === 'proxy' || r === 'direct' || r === 'auto') {
		return r;
	}
	return 'auto';
}

function save_profile_raw(sec_id, raw_body) {
	if (!sec_id || !raw_body || length(raw_body) === 0) return;
	if (!match(sec_id, /^[A-Za-z0-9_]+$/)) return;
	util.exec_cmd('mkdir -p /etc/singbox/profiles');
	util.write_file('/etc/singbox/profiles/' + sec_id + '.raw', raw_body);
}

function parse_sub_payload(body) {
	let is_full = parser.is_full_singbox_profile(body);
	let nodes = [];
	let full_obj = null;
	if (is_full) {
		full_obj = json(body);
		for (let ob in full_obj.outbounds) {
			if (ob.type !== 'direct' && ob.type !== 'block' && ob.type !== 'dns' && ob.type !== 'selector' && ob.type !== 'urltest') {
				push(nodes, ob);
			}
		}
	} else {
		nodes = parser.parse_subscription_text(body);
	}
	return { is_full: is_full, full_obj: full_obj, nodes: nodes };
}

function fetch_and_parse_sub(url, update_route) {
	let safe_url = trim(url || '');
	if (length(safe_url) === 0) {
		return { success: false, error: 'Subscription URL is empty. Click Edit or paste a link first.' };
	}

	let mode = normalize_update_route(update_route);
	let route_used = 'inline';
	let body = '';
	let parsed = null;

	if (util.starts_with(safe_url, 'http://') || util.starts_with(safe_url, 'https://')) {
		let escaped_url = util.sh_escape(safe_url);
		let st = get_service_status();

		let try_curl = function(use_proxy) {
			let proxy_flag = use_proxy ? internal_proxy_curl_arg() : " --noproxy '*' ";
			let args = "-s -k -L --proto =http,https --proto-redir =http,https --connect-timeout 8 --max-time 20" + proxy_flag + "-H 'User-Agent: sing-box' '" + escaped_url + "'";
			let resp = use_proxy ? util.exec_cmd('curl ' + args) : curl_direct_fetch(args, safe_url);
			if (!resp || length(trim(resp)) === 0) return null;
			let check = parse_sub_payload(resp);
			if (!check.is_full && length(check.nodes) === 0) return null;
			return { body: resp, parsed: check };
		};

		let got = null;
		if (mode === 'direct') {
			got = try_curl(false);
			if (!got) {
				return { success: false, error: 'Direct fetch failed or returned invalid subscription (no proxy used).' };
			}
			route_used = 'direct';
		} else if (mode === 'proxy') {
			if (!st.running) {
				return { success: false, error: 'Sing-box proxy is not running. Start the core first or select Auto / Direct.' };
			}
			got = try_curl(true);
			if (!got) {
				return { success: false, error: 'Proxy fetch failed via 127.0.0.1:' + get_proxy_settings().mixed_port + '. Check active node or try Direct / Auto.' };
			}
			route_used = 'proxy';
		} else {
			// Auto: try proxy first when running (instant on censored URLs), then gracefully fall back to direct
			if (st.running) {
				got = try_curl(true);
				if (got) {
					route_used = 'proxy';
				}
			}
			if (!got) {
				got = try_curl(false);
				if (got) {
					route_used = 'direct';
				}
			}
			if (!got) {
				return { success: false, error: 'Auto fetch failed via both Proxy and Direct routes (empty or invalid subscription).' };
			}
		}

		body = got.body;
		parsed = got.parsed;
	} else {
		body = safe_url;
		parsed = parse_sub_payload(body);
		if (!parsed.is_full && length(parsed.nodes) === 0) {
			return { success: false, error: 'No valid proxy nodes found in subscription' };
		}
	}

	return {
		success: true,
		is_full: parsed.is_full,
		full_obj: parsed.full_obj,
		raw_body: body,
		nodes: parsed.nodes,
		route_used: route_used
	};
};

function apply_config_and_restart(cur_node, prev_raw, prev_nodes, prev_cfg) {
	util.exec_cmd('rm -f /tmp/singbox/proxy_v6_cap.json');
	generate_active_config(cur_node);

	let chk = util.exec_cmd('/usr/bin/sing-box check -c /tmp/singbox/config.json && echo __SB_OK__');
	if (index(chk, '__SB_OK__') < 0) {
		if (prev_raw) {
			util.write_file('/etc/singbox/profile_raw.json', prev_raw);
		} else {
			util.exec_cmd('rm -f /etc/singbox/profile_raw.json');
		}
		if (prev_nodes) util.write_file('/etc/singbox/nodes.json', prev_nodes);
		if (prev_cfg) util.write_file('/tmp/singbox/config.json', prev_cfg);
		return { success: false, error: 'Generated configuration invalid: ' + trim(chk) };
	}

	let st_before = get_service_status();
	if (st_before.running) {
		let meta = get_clash_runtime_meta();
		let auth = clash_auth_flag(meta.secret);
		util.exec_cmd('curl -s --connect-timeout 2' + auth + '-X DELETE http://127.0.0.1:' + meta.port + '/connections 2>/dev/null; curl -s --connect-timeout 2' + auth + '-X POST http://127.0.0.1:' + meta.port + '/dns/flush 2>/dev/null');
	}

	service_action('restart');
	util.exec_cmd('sleep 1');
	let st = get_service_status();
	if (!st.running) {
		let err_log = trim(util.exec_cmd("logread | grep -i -E 'singbox|sing-box' | tail -n 5"));
		if (prev_raw) {
			util.write_file('/etc/singbox/profile_raw.json', prev_raw);
		} else {
			util.exec_cmd('rm -f /etc/singbox/profile_raw.json');
		}
		if (prev_nodes) util.write_file('/etc/singbox/nodes.json', prev_nodes);
		if (prev_cfg) util.write_file('/tmp/singbox/config.json', prev_cfg);
		service_action('restart');
		return {
			success: false,
			error: 'Sing-box stopped immediately after start (rolled back): ' + (length(err_log) > 0 ? err_log : 'check Logs tab')
		};
	}

	flush_network_caches();
	return { success: true };
};

export function sync_auto_update_cron() {
	let has_auto = false;
	try {
		let cur = uci.cursor();
		if (cur) {
			cur.foreach('singbox', 'profile', function(s) {
				if (!has_auto && type(s) === 'object') {
					let auto_up = ('' + (s.auto_update || '1')) !== '0';
					let u = trim('' + (s.url || ''));
					if (auto_up && length(u) > 0) {
						has_auto = true;
					}
				}
			});
		}
	} catch (e) {}

	let cron_line = '0 * * * * /usr/bin/singbox-ctl sub-update-scheduled >/dev/null 2>&1';
	let cmd = "mkdir -p /etc/crontabs; touch /etc/crontabs/root; " +
		"CRON_TMP=\"/tmp/sb_cron_$$.tmp\"; " +
		"grep -v 'singbox-ctl sub-update' /etc/crontabs/root > \"$CRON_TMP\" 2>/dev/null || true; ";
	if (has_auto) {
		cmd += "printf '%s\\n' '" + cron_line + "' >> \"$CRON_TMP\"; ";
	}
	cmd += "mv -f \"$CRON_TMP\" /etc/crontabs/root; " +
		"if [ -s /etc/crontabs/root ]; then /etc/init.d/cron enable >/dev/null 2>&1 || true; /etc/init.d/cron restart >/dev/null 2>&1 || true; " +
		"else /etc/init.d/cron reload >/dev/null 2>&1 || true; fi";
	util.exec_cmd(cmd);
	return { success: true, cron_active: has_auto };
};

function get_active_profile_id() {
	try {
		let cur = uci.cursor();
		if (cur) {
			let ap = trim('' + (cur.get('singbox', 'main', 'active_profile') || ''));
			if (length(ap) > 0 && match(ap, /^[A-Za-z0-9_]+$/)) {
				let sec_obj = cur.get_all('singbox', ap);
				if (type(sec_obj) === 'object' && sec_obj['.type'] === 'profile') {
					return ap;
				}
			}
		}
	} catch (e) {}
	return '';
}

export function update_subscription(url, profile_sec, update_route, force_activate, is_scheduled) {
	if (profile_sec !== null && length('' + profile_sec) > 0 && !util.is_safe_id('' + profile_sec)) {
		return { success: false, error: 'Invalid profile id' };
	}
	let safe_sec = profile_sec ? trim('' + profile_sec) : '';

	let target_url = trim(url || '');
	if (length(target_url) === 0 && length(safe_sec) > 0) {
		target_url = trim(uci_get_opt(safe_sec, 'url', ''));
	}
	if (length(target_url) === 0) {
		target_url = trim(uci_get_opt('main', 'sub_url', ''));
	}

	let route_pref = trim(update_route || '');
	if (length(route_pref) === 0 && length(safe_sec) > 0) {
		route_pref = trim(uci_get_opt(safe_sec, 'update_route', ''));
	}
	let safe_route = normalize_update_route(route_pref);

	let parsed = fetch_and_parse_sub(target_url, safe_route);
	if (!parsed.success) return parsed;

	let now_ts = '' + time();
	if (length(safe_sec) > 0) {
		let existing_raw = util.read_file('/etc/singbox/profiles/' + safe_sec + '.raw');
		if (is_scheduled === true && existing_raw !== null && existing_raw === parsed.raw_body) {
			util.exec_cmd('mkdir -p /tmp/singbox');
			util.write_file('/tmp/singbox/sub_ts_' + safe_sec, now_ts);
			return {
				success: true,
				unchanged: true,
				count: length(parsed.nodes),
				full_profile: parsed.is_full,
				route_used: parsed.route_used,
				update_route: safe_route,
				activated: false,
				tunnel_restarted: false,
				dns_flushed: false
			};
		}
	}

	let active_id = get_active_profile_id();
	let should_apply = (length(safe_sec) === 0 || force_activate === true || length(active_id) === 0 || active_id === safe_sec);

	if (length(safe_sec) > 0) {
		save_profile_raw(safe_sec, parsed.raw_body);
		util.exec_cmd('mkdir -p /tmp/singbox');
		util.write_file('/tmp/singbox/sub_ts_' + safe_sec, now_ts);
	}

	let tunnel_restarted = false;
	if (should_apply) {
		let cur_node = get_current_node();
		let prev_raw = util.read_file('/etc/singbox/profile_raw.json');
		let prev_nodes = util.read_file('/etc/singbox/nodes.json');
		let prev_cfg = util.read_file('/tmp/singbox/config.json');

		if (parsed.is_full) {
			util.write_file('/etc/singbox/profile_raw.json', parsed.raw_body);
		} else {
			util.exec_cmd('rm -f /etc/singbox/profile_raw.json');
		}
		util.write_json('/etc/singbox/nodes.json', parsed.nodes);

		let res = apply_config_and_restart(cur_node, prev_raw, prev_nodes, prev_cfg);
		if (!res.success) return res;
		tunnel_restarted = true;
	}

	let now_str = trim(util.exec_cmd('date "+%Y-%m-%d %H:%M"'));
	try {
		let cur = uci.cursor();
		if (cur) {
			if (should_apply) {
				cur.set('singbox', 'main', 'sub_url', target_url);
				if (length(safe_sec) > 0) {
					cur.set('singbox', 'main', 'active_profile', safe_sec);
				} else {
					cur.delete('singbox', 'main', 'active_profile');
				}
			}
			if (length(safe_sec) > 0) {
				cur.set('singbox', safe_sec, 'url', target_url);
				cur.set('singbox', safe_sec, 'update_route', safe_route);
				cur.set('singbox', safe_sec, 'node_count', '' + length(parsed.nodes));
				cur.set('singbox', safe_sec, 'last_update', now_str);
				cur.set('singbox', safe_sec, 'last_update_ts', now_ts);
			}
			cur.save('singbox');
			cur.commit('singbox');
		}
	} catch (e) {}

	return {
		success: true,
		count: length(parsed.nodes),
		nodes: parsed.nodes,
		full_profile: parsed.is_full,
		route_used: parsed.route_used,
		update_route: safe_route,
		activated: should_apply,
		tunnel_restarted: tunnel_restarted,
		dns_flushed: tunnel_restarted
	};
};

export function get_profiles() {
	let profiles = [];
	let fallback_url = trim(uci_get_opt('main', 'sub_url', ''));
	let active_id = get_active_profile_id();
	try {
		let cur = uci.cursor();
		if (cur) {
			cur.foreach('singbox', 'profile', function(s) {
				if (type(s) !== 'object' || !s['.name']) return;
				let sec = s['.name'];
				let name = trim('' + (s.name || '')) || sec;
				let url = trim('' + (s.url || ''));
				if (sec === 'default' && length(url) === 0) {
					if (length(fallback_url) > 0) {
						url = fallback_url;
					} else {
						return;
					}
				}
				let auto_up = ('' + (s.auto_update || '1')) !== '0';
				let interval = trim('' + (s.interval || '')) || '12';
				let last_update = trim('' + (s.last_update || '')) || '-';
				let last_update_ts = int('' + (s.last_update_ts || '0'));
				let node_count = int('' + (s.node_count || '0'));
				let update_route = normalize_update_route(s.update_route || '');
				let has_raw = util.file_exists('/etc/singbox/profiles/' + sec + '.raw');
				let is_active = (length(active_id) > 0) ? (sec === active_id) : (length(profiles) === 0);
				push(profiles, {
					id: sec,
					name: name,
					url: url,
					auto_update: auto_up,
					interval: interval,
					last_update: last_update,
					last_update_ts: last_update_ts,
					node_count: node_count,
					update_route: update_route,
					has_raw: has_raw,
					active: is_active
				});
			});
		}
	} catch (e) {}
	return profiles;
};

export function get_profile_content(profile_sec) {
	let sec = trim(profile_sec || '');
	if (length(sec) === 0 || !match(sec, /^[A-Za-z0-9_]+$/)) {
		return { success: false, error: 'Invalid profile id' };
	}

	let profs = get_profiles();
	let target_prof = null;
	for (let p in profs) {
		if (p && p.id === sec) {
			target_prof = p;
			break;
		}
	}
	if (!target_prof) {
		return { success: false, error: 'Profile not found' };
	}

	let raw_path = '/etc/singbox/profiles/' + sec + '.raw';
	let raw_content = util.read_file(raw_path);
	let source_kind = 'saved';
	if (!raw_content || length(trim(raw_content)) === 0) {
		let main_url = trim(uci_get_opt('main', 'sub_url', ''));
		if ((length(profs) === 1 || (length(main_url) > 0 && target_prof.url === main_url)) && util.file_exists('/etc/singbox/profile_raw.json')) {
			raw_content = util.read_file('/etc/singbox/profile_raw.json');
			source_kind = 'active_raw';
		} else if (length(profs) === 1 && util.file_exists('/etc/singbox/nodes.json')) {
			raw_content = util.read_file('/etc/singbox/nodes.json');
			source_kind = 'nodes_fallback';
		}
	}

	let active_cfg = util.read_file('/tmp/singbox/config.json') || '';
	let fmt = 'empty';
	if (raw_content && length(trim(raw_content)) > 0) {
		try {
			json(raw_content);
			fmt = 'json';
		} catch (e) {
			fmt = match(raw_content, /(^|\n)\s*proxies\s*:/) ? 'yaml' : 'text';
		}
	}

	return {
		success: true,
		id: sec,
		name: target_prof.name,
		url: target_prof.url,
		update_route: target_prof.update_route || 'auto',
		node_count: target_prof.node_count || 0,
		last_update: target_prof.last_update || '-',
		format: fmt,
		source: source_kind,
		raw_content: raw_content || '',
		active_config: active_cfg
	};
};

export function save_profile_content(profile_sec, content) {
	let sec = trim(profile_sec || '');
	if (length(sec) === 0 || !match(sec, /^[A-Za-z0-9_]+$/)) {
		return { success: false, error: 'Invalid profile id' };
	}
	let raw_body = '' + (content || '');
	if (length(trim(raw_body)) === 0) {
		return { success: false, error: 'Profile content cannot be empty' };
	}

	let profs = get_profiles();
	let target_prof = null;
	for (let p in profs) {
		if (p && p.id === sec) {
			target_prof = p;
			break;
		}
	}
	if (!target_prof) {
		return { success: false, error: 'Profile not found' };
	}

	let parsed = parse_sub_payload(raw_body);
	if (!parsed.is_full && length(parsed.nodes) === 0) {
		return { success: false, error: 'Invalid profile content: expected valid Sing-box JSON, Clash YAML proxies, or proxy links.' };
	}

	let active_id = get_active_profile_id();
	let is_active = (length(active_id) === 0 || active_id === sec);
	let now_str = trim(util.exec_cmd('date "+%Y-%m-%d %H:%M"'));
	let now_ts = '' + time();

	if (is_active) {
		let cur_node = get_current_node();
		let prev_raw = util.read_file('/etc/singbox/profile_raw.json');
		let prev_nodes = util.read_file('/etc/singbox/nodes.json');
		let prev_cfg = util.read_file('/tmp/singbox/config.json');

		if (parsed.is_full) {
			util.write_file('/etc/singbox/profile_raw.json', raw_body);
		} else {
			util.exec_cmd('rm -f /etc/singbox/profile_raw.json');
		}
		util.write_json('/etc/singbox/nodes.json', parsed.nodes);

		let res = apply_config_and_restart(cur_node, prev_raw, prev_nodes, prev_cfg);
		if (!res.success) return res;
	} else {
		let feat = get_features();
		let pcfg = get_proxy_settings();
		let dev_rules = resolve_device_rules_for_config();
		let ipv6_ok = has_global_ipv6();
		let proxy_v6_ok = resolve_proxy_has_ipv6(feat, feat.current_node);
		let mem_total_mb = get_mem_total_mb();
		let caps = detect_core_capabilities();
		let test_conf = null;
		if (parsed.is_full) {
			test_conf = parser.adapt_full_profile(parsed.full_obj, {
				clash_api_port: feat.clash_port,
				clash_api_enabled: caps.clash_api,
				mixed_port: pcfg.mixed_port,
				mixed_lan_access: pcfg.mixed_lan_access,
				mixed_user: pcfg.mixed_user,
				mixed_pass: pcfg.mixed_pass,
				device_rules: dev_rules,
				wan_dns: detect_wan_dns(),
				ntp_servers: get_ntp_servers(),
				default_node: feat.current_node,
				mode: feat.mode,
				tun_stack: feat.tun_stack,
				log_level: feat.log_level,
				log_enabled: feat.log_enabled,
				has_ipv6: ipv6_ok,
				proxy_has_ipv6: proxy_v6_ok,
				ipv6_proxy: feat.ipv6_proxy,
				disable_fakeip: feat.disable_fakeip,
				block_ads: feat.block_ads,
				bypass_iran: feat.bypass_iran,
				mem_total_mb: mem_total_mb
			});
		} else {
			let dns_cfg = get_dns_settings();
			test_conf = gen.generate_config({
				nodes: parsed.nodes,
				tproxy_port: int(uci_get_port('main', 'tproxy_port', '1536')),
				mixed_port: pcfg.mixed_port,
				mixed_lan_access: pcfg.mixed_lan_access,
				mixed_user: pcfg.mixed_user,
				mixed_pass: pcfg.mixed_pass,
				device_rules: dev_rules,
				clash_api_port: int(uci_get_port('main', 'clash_api_port', '9090')),
				clash_api_enabled: caps.clash_api,
				bypass_iran: feat.bypass_iran,
				block_ads: feat.block_ads,
				default_node: feat.current_node,
				mode: feat.mode,
				tun_stack: feat.tun_stack,
				log_level: feat.log_level,
				log_enabled: feat.log_enabled,
				has_ipv6: ipv6_ok,
				ipv6_proxy: feat.ipv6_proxy,
				disable_fakeip: feat.disable_fakeip,
				wan_dns: detect_wan_dns(),
				ntp_servers: get_ntp_servers(),
				remote_dns: dns_cfg.remote_dns,
				custom_remote_dns: dns_cfg.custom_remote_dns,
				direct_dns: dns_cfg.direct_dns,
				custom_direct_dns: dns_cfg.custom_direct_dns,
				dns_strategy: dns_cfg.dns_strategy,
				dns_hijack: dns_cfg.dns_hijack,
				mem_total_mb: mem_total_mb
			});
		}
		util.write_json('/tmp/sb_edit_check.json', test_conf);
		let chk = util.exec_cmd('/usr/bin/sing-box check -c /tmp/sb_edit_check.json && echo __SB_OK__');
		util.exec_cmd('rm -f /tmp/sb_edit_check.json');
		if (index(chk, '__SB_OK__') < 0) {
			return { success: false, error: 'Validation failed: ' + trim(chk) };
		}
	}

	save_profile_raw(sec, raw_body);
	util.exec_cmd("uci set singbox." + sec + ".node_count='" + length(parsed.nodes) + "'; " +
		"uci set singbox." + sec + ".last_update='" + now_str + "'; " +
		"uci set singbox." + sec + ".last_update_ts='" + now_ts + "'; uci commit singbox");

	return {
		success: true,
		id: sec,
		count: length(parsed.nodes),
		full_profile: parsed.is_full,
		activated: is_active,
		tunnel_restarted: is_active,
		dns_flushed: is_active
	};
};

export function activate_profile(profile_sec) {
	let sec = trim(profile_sec || '');
	if (length(sec) === 0 || !match(sec, /^[A-Za-z0-9_]+$/)) {
		return { success: false, error: 'Invalid profile id' };
	}

	let profs = get_profiles();
	let target = null;
	for (let p in profs) {
		if (p && p.id === sec) {
			target = p;
			break;
		}
	}
	if (!target) {
		return { success: false, error: 'Profile not found' };
	}

	let raw_body = util.read_file('/etc/singbox/profiles/' + sec + '.raw');
	if (!raw_body || length(trim(raw_body)) === 0) {
		if (target.url && length(trim(target.url)) > 0) {
			return update_subscription(target.url, sec, target.update_route || 'auto', true);
		}
		return { success: false, error: 'No cached content or URL found for this profile.' };
	}

	let parsed = parse_sub_payload(raw_body);
	if (!parsed.is_full && length(parsed.nodes) === 0) {
		return { success: false, error: 'Saved profile content contains no valid nodes.' };
	}

	let cur_node = get_current_node();
	let prev_raw = util.read_file('/etc/singbox/profile_raw.json');
	let prev_nodes = util.read_file('/etc/singbox/nodes.json');
	let prev_cfg = util.read_file('/tmp/singbox/config.json');

	if (parsed.is_full) {
		util.write_file('/etc/singbox/profile_raw.json', raw_body);
	} else {
		util.exec_cmd('rm -f /etc/singbox/profile_raw.json');
	}
	util.write_json('/etc/singbox/nodes.json', parsed.nodes);

	let res = apply_config_and_restart(cur_node, prev_raw, prev_nodes, prev_cfg);
	if (!res.success) return res;

	let esc_url = util.sh_escape(target.url || '');
	util.exec_cmd("uci set singbox.main.active_profile='" + util.sh_escape(sec) + "'; " +
		(length(esc_url) > 0 ? ("uci set singbox.main.sub_url='" + esc_url + "'; ") : "") +
		"uci commit singbox");

	return {
		success: true,
		id: sec,
		name: target.name,
		count: length(parsed.nodes),
		full_profile: parsed.is_full
	};
};

export function update_all_profiles(update_route) {
	let route_override = trim(update_route || '');
	let has_override = (route_override === 'auto' || route_override === 'proxy' || route_override === 'direct');
	let profs = get_profiles();
	let targets = [];
	for (let p in profs) {
		if (p && p.url && length(trim(p.url)) > 0) {
			push(targets, p);
		}
	}
	if (length(targets) === 0) {
		let main_url = trim(uci_get_opt('main', 'sub_url', ''));
		if (length(main_url) === 0) {
			return { success: false, error: 'No subscription profiles with a URL found.' };
		}
		return update_subscription(main_url, null, has_override ? route_override : 'auto', true);
	}

	if (length(targets) === 1) {
		let r_mode = has_override ? route_override : (targets[0].update_route || 'auto');
		let single = update_subscription(targets[0].url, targets[0].id, r_mode, true);
		if (!single.success) return single;
		single.updated = 1;
		single.failed = 0;
		single.total_profiles = 1;
		single.results = [{ name: targets[0].name, success: true, count: single.count, route_used: single.route_used }];
		return single;
	}

	let cur_node = get_current_node();
	let active_id = get_active_profile_id();
	let prev_raw = util.read_file('/etc/singbox/profile_raw.json');
	let prev_nodes = util.read_file('/etc/singbox/nodes.json');
	let prev_cfg = util.read_file('/tmp/singbox/config.json');

	let active_parsed = null;
	let results = [];
	let updated = 0;
	let failed = 0;
	let now_str = trim(util.exec_cmd('date "+%Y-%m-%d %H:%M"'));
	let now_ts = '' + time();

	for (let p in targets) {
		let r_mode = has_override ? route_override : (p.update_route || 'auto');
		let parsed = fetch_and_parse_sub(p.url, r_mode);
		if (!parsed.success) {
			failed++;
			push(results, { name: p.name, success: false, error: parsed.error });
			continue;
		}
		updated++;
		save_profile_raw(p.id, parsed.raw_body);
		util.exec_cmd('mkdir -p /tmp/singbox');
		util.write_file('/tmp/singbox/sub_ts_' + p.id, now_ts);
		util.exec_cmd("uci set singbox." + p.id + ".node_count='" + length(parsed.nodes) + "'; " +
			"uci set singbox." + p.id + ".last_update='" + now_str + "'; " +
			"uci set singbox." + p.id + ".last_update_ts='" + now_ts + "'; uci commit singbox");

		if (p.id === active_id || (!active_parsed && length(active_id) === 0)) {
			active_parsed = parsed;
			if (length(active_id) === 0) active_id = p.id;
		}
		push(results, { name: p.name, success: true, count: length(parsed.nodes), route_used: parsed.route_used });
	}

	if (updated === 0) {
		return { success: false, error: 'Failed to update any subscription profile.', results: results };
	}

	let final_count = 0;
	let tunnel_restarted = false;
	if (active_parsed) {
		if (active_parsed.is_full) {
			util.write_file('/etc/singbox/profile_raw.json', active_parsed.raw_body);
		} else {
			util.exec_cmd('rm -f /etc/singbox/profile_raw.json');
		}
		util.write_json('/etc/singbox/nodes.json', active_parsed.nodes);
		final_count = length(active_parsed.nodes);

		let res = apply_config_and_restart(cur_node, prev_raw, prev_nodes, prev_cfg);
		if (!res.success) return res;
		tunnel_restarted = true;
	} else {
		final_count = length(get_active_nodes());
	}

	return {
		success: true,
		updated: updated,
		failed: failed,
		total_profiles: length(targets),
		count: final_count,
		results: results,
		tunnel_restarted: tunnel_restarted,
		dns_flushed: tunnel_restarted
	};
};

export function run_scheduled_updates() {
	let profs = get_profiles();
	let now_ts = int(time());
	let due = 0;
	let updated = 0;
	for (let p in profs) {
		if (!p || !p.auto_update || !p.url || length(trim(p.url)) === 0) continue;
		let iv_hours = int(p.interval || '12');
		if (iv_hours < 1) iv_hours = 1;
		let iv_sec = iv_hours * 3600;
		let last_ts = int(p.last_update_ts || 0);
		let tmp_ts = int(trim(util.read_file('/tmp/singbox/sub_ts_' + p.id) || '0'));
		if (tmp_ts > last_ts) last_ts = tmp_ts;
		if (last_ts === 0 || (now_ts - last_ts) >= iv_sec) {
			due++;
			let r = update_subscription(p.url, p.id, p.update_route || 'auto', false, true);
			if (r && r.success) updated++;
		}
	}
	return { success: true, due: due, updated: updated };
};

export function save_profile(name, url, existing_id, update_route, auto_update, interval) {
	if (!name || !url) return { success: false, error: 'Name and URL are required' };
	let safe_name = trim(name);
	let safe_url = trim(url);
	let safe_route = normalize_update_route(update_route);
	let auto_val = (auto_update === false || auto_update === 0 || auto_update === '0' || auto_update === 'false') ? '0' : '1';
	let iv_num = int(trim('' + (interval || '12')));
	if (iv_num < 1) iv_num = 12;
	if (iv_num > 720) iv_num = 720;

	let sec_id = trim(existing_id || '');
	let is_new = false;
	let cur = uci.cursor();
	let existing_ok = false;
	if (util.is_safe_id(sec_id) && sec_id !== 'main' && sec_id !== 'default') {
		if (cur) {
			let sec_obj = cur.get_all('singbox', sec_id);
			if (type(sec_obj) === 'object' && sec_obj['.type'] === 'profile') {
				existing_ok = true;
			}
		}
	}
	if (!existing_ok) {
		if (length(sec_id) > 0 && (sec_id === 'main' || sec_id === 'default' || !util.is_safe_id(sec_id))) {
			return { success: false, error: 'Invalid or reserved profile id' };
		}
		sec_id = 'prof_' + substr(util.exec_cmd("printf '%s' '" + util.sh_escape(safe_name) + "' | md5sum | cut -c1-8"), 0, 8);
		if (cur) {
			let suffix = 1;
			let base_id = sec_id;
			while (type(cur.get_all('singbox', sec_id)) === 'object' && suffix < 50) {
				sec_id = base_id + '_' + suffix;
				suffix++;
			}
		}
		is_new = true;
	}

	if (cur) {
		let def_sec = cur.get_all('singbox', 'default');
		if (type(def_sec) === 'object' && length(trim('' + (def_sec.url || ''))) === 0) {
			cur.delete('singbox', 'default');
		}
		cur.set('singbox', sec_id, 'profile');
		cur.set('singbox', sec_id, 'name', safe_name);
		cur.set('singbox', sec_id, 'url', safe_url);
		cur.set('singbox', sec_id, 'update_route', safe_route);
		cur.set('singbox', sec_id, 'auto_update', auto_val);
		cur.set('singbox', sec_id, 'interval', '' + iv_num);
		cur.save('singbox');
		cur.commit('singbox');
	}

	sync_auto_update_cron();
	let active_id = get_active_profile_id();
	let should_activate = (is_new || length(active_id) === 0 || active_id === sec_id);
	return update_subscription(safe_url, sec_id, safe_route, should_activate);
};

export function delete_profile(name) {
	if (!name) return { success: false, error: 'Profile name required' };
	let profs = get_profiles();
	let active_id = get_active_profile_id();
	for (let p in profs) {
		if (p.id === name || p.name === name) {
			if (!util.is_safe_id(p.id) || p.id === 'main') {
				return { success: false, error: 'Invalid profile id' };
			}
			let cur = uci.cursor();
			if (cur) {
				cur.delete('singbox', p.id);
				cur.save('singbox');
				cur.commit('singbox');
			}
			util.exec_cmd("rm -f '/etc/singbox/profiles/" + util.sh_escape(p.id) + ".raw'");
			sync_auto_update_cron();
			let rem = get_profiles();
			if (length(rem) === 0) {
				util.exec_cmd('rm -f /etc/singbox/profile_raw.json');
				util.write_json('/etc/singbox/nodes.json', []);
				if (cur) {
					cur.delete('singbox', 'main', 'active_profile');
					cur.set('singbox', 'main', 'current_node', 'direct');
					cur.save('singbox');
					cur.commit('singbox');
				}
				generate_active_config('direct');
				service_action('restart');
			} else if (p.id === active_id) {
				activate_profile(rem[0].id);
			}
			return { success: true };
		}
	}
	return { success: false, error: 'Profile not found' };
};

export function test_node_latency(tag, server, port) {
	if (!server && !tag) return { tag: tag, delay: -1 };

	let parse_sec_to_ms = function(sec_str) {
		let dp = split(trim(sec_str || '0'), '.');
		let whole = int(dp[0] || '0');
		let frac = length(dp) > 1 ? int(substr(dp[1] + '000', 0, 3)) : 0;
		let ms = whole * 1000 + frac;
		return ms > 0 ? ms : 1;
	};

	let tcp_curl_direct = function(host, tcp_port) {
		if (!host || !tcp_port || !util.is_safe_host(host)) return -1;
		let clean_h = replace(trim('' + host), /^\[|\]$/g, '');
		let target_h = (index(clean_h, ':') >= 0) ? ('[' + clean_h + ']') : clean_h;
		let p_num = int(tcp_port);
		if (p_num <= 0 || p_num > 65535) return -1;
		let res_flag = direct_resolve_flag(clean_h, p_num);
		let cmd = direct_cmd("curl -s -g" + res_flag + "--noproxy '*' --connect-timeout 2 --max-time 2 -o /dev/null -w '%{exitcode} %{time_connect}' 'http://" + target_h + ":" + p_num + "/' 2>/dev/null") + " || true";
		let res = trim(util.exec_cmd(cmd));
		let cols = split(res, /\s+/);
		if (length(cols) >= 2) {
			let rc = cols[0];
			let conn_s = cols[1];
			if (rc !== '7' && rc !== '28' && rc !== '6' && match(conn_s, /^[0-9.]+$/)) {
				let ms = parse_sec_to_ms(conn_s);
				if (ms > 0 && conn_s !== '0.000000') return ms;
			}
		}
		return -1;
	};

	// Host Reachability Probe mode (used by Tools -> Host Reachability Test)
	if (!tag || tag === 'ping') {
		let raw_host = trim('' + (server || ''));
		let explicit_scheme = '';
		if (index(raw_host, 'http://') === 0) explicit_scheme = 'http';
		else if (index(raw_host, 'https://') === 0) explicit_scheme = 'https';
		raw_host = replace(raw_host, /^[a-zA-Z]+:\/\//, '');
		raw_host = replace(raw_host, /\/.*$/, '');
		raw_host = trim(raw_host);

		let host = raw_host;
		let user_port = int(port || 0);
		let mv6 = match(raw_host, /^\[([0-9a-fA-F:]+)\]:([0-9]+)$/);
		if (mv6 && length(mv6) > 2) {
			host = mv6[1];
			user_port = int(mv6[2]);
		} else {
			let mv4 = match(raw_host, /^([^:]+):([0-9]+)$/);
			if (mv4 && length(mv4) > 2) {
				host = mv4[1];
				user_port = int(mv4[2]);
			}
		}
		host = replace(host, /^\[|\]$/g, '');
		if (!util.is_safe_host(host)) {
			return { tag: tag, host: host, delay: -1, success: false, error: 'Invalid host or IP address' };
		}

		let url_host = (index(host, ':') >= 0) ? ('[' + host + ']') : host;
		let st = get_service_status();

		let probe_via_curl = function(use_proxy, scheme, target_port) {
			let pflag = use_proxy ? internal_proxy_curl_arg() : (direct_resolve_flag(host, target_port || (scheme === 'https' ? 443 : 80)) + " --noproxy '*' ");
			let port_suffix = (target_port && ((scheme === 'https' && target_port !== 443) || (scheme === 'http' && target_port !== 80))) ? (':' + target_port) : '';
			let target_url = scheme + '://' + url_host + port_suffix + '/';
			let raw_curl = "curl -s -k -I" + pflag + "--connect-timeout 3 --max-time 4 -o /dev/null -w '%{exitcode} %{http_code} %{time_total}' '" + replace(target_url, /'/g, "'\\''") + "' 2>/dev/null";
			let cmd = (use_proxy ? raw_curl : direct_cmd(raw_curl)) + " || true";
			let out = trim(util.exec_cmd(cmd));
			let cols = split(out, /\s+/);
			if (length(cols) >= 3) {
				let hcode = cols[1];
				let tot = cols[2];
				if (hcode !== '000' && match(hcode, /^[1-5][0-9][0-9]$/)) {
					return {
						delay: parse_sec_to_ms(tot),
						http_code: hcode,
						port: target_port || (scheme === 'https' ? 443 : 80),
						method: (scheme === 'https') ? 'HTTPS' : 'HTTP',
						route: use_proxy ? 'Sing-box Core' : 'Direct WAN'
					};
				}
			}
			return null;
		};

		// 1. Route through Sing-box mixed proxy when active (reflects real client proxy + split-routing path)
		if (st.running) {
			let tries = [];
			if (explicit_scheme === 'http' || user_port === 80) {
				push(tries, ['http', user_port || 80]);
				if (!explicit_scheme && user_port !== 80) push(tries, ['https', 443]);
			} else if (user_port > 0 && user_port !== 80 && user_port !== 443) {
				push(tries, ['http', user_port]);
				push(tries, ['https', user_port]);
			} else {
				push(tries, ['https', 443]);
				push(tries, ['http', 80]);
			}
			for (let t in tries) {
				let hit = probe_via_curl(true, t[0], t[1]);
				if (hit) {
					return {
						tag: tag,
						host: host,
						port: hit.port,
						delay: hit.delay,
						http_code: hit.http_code,
						method: hit.method,
						route: hit.route,
						success: true
					};
				}
			}
		}

		// 2. Fallback to Direct WAN (skip if host resolves to FakeIP 198.18.0.0/15 while proxy already failed)
		let ping_out = util.exec_cmd("sh -c 'ping -c 1 -W 2 -- \"$1\" 2>&1' -- '" + util.sh_escape(host) + "'");
		let is_fakeip = (ping_out && (index(ping_out, '(198.18.') >= 0 || index(ping_out, '(198.19.') >= 0));
		if (ping_out && !is_fakeip) {
			let pm = match(ping_out, /time=([0-9\.]+)\s*ms/);
			if (pm && pm[1]) {
				let d = int(pm[1]);
				if (d > 0) {
					return { tag: tag, host: host, port: 0, delay: d, http_code: '-', method: 'ICMP', route: 'Direct WAN', success: true };
				}
			}
		}

		if (!is_fakeip) {
			let direct_hit = probe_via_curl(false, (user_port === 80) ? 'http' : 'https', (user_port > 0) ? user_port : 443) ||
				probe_via_curl(false, 'http', (user_port > 0 && user_port !== 443) ? user_port : 80);
			if (direct_hit) {
				return {
					tag: tag,
					host: host,
					port: direct_hit.port,
					delay: direct_hit.delay,
					http_code: direct_hit.http_code,
					method: direct_hit.method,
					route: direct_hit.route,
					success: true
				};
			}

			let tcp_ms = tcp_curl_direct(host, (user_port > 0) ? user_port : 443);
			if (tcp_ms > 0) {
				return { tag: tag, host: host, port: (user_port > 0) ? user_port : 443, delay: tcp_ms, http_code: '-', method: 'TCP', route: 'Direct WAN', success: true };
			}
		}

		return { tag: tag, host: host, delay: -1, success: false };
	}

	// Proxy Node Latency mode (used by Nodes tab)
	// Method 1: Clash API via Sing-Box Core (dynamic clash_api_port + optional secret) if active
	if (tag) {
		let meta = get_clash_runtime_meta();
		let auth_hdr = clash_auth_flag(meta.secret);
		let enc = url_encode(tag);
		let cmd = "curl -s -m 3" + auth_hdr + "'http://127.0.0.1:" + meta.port + "/proxies/" + enc + "/delay?url=https://cp.cloudflare.com/generate_204&timeout=2500'";
		let out = util.exec_cmd(cmd);
		if (out) {
			let m = match(out, /"delay"\s*:\s*([0-9]+)/);
			if (m && m[1]) {
				let d = int(m[1]);
				if (d > 0) {
					return { tag: tag, delay: d };
				}
			}
		}
	}

	// Method 2: Fallback to direct ICMP ping if server is available (if nobody ICMP socket is restricted, fall through to TCP)
	if (server) {
		let clean_srv = replace(trim('' + server), /^\[|\]$/g, '');
		if (util.is_safe_host(clean_srv)) {
			let ping_bin = (index(clean_srv, ':') >= 0) ? 'ping -6' : 'ping';
			let ping_cmd = direct_cmd(ping_bin + " -c 1 -W 2 -- '" + util.sh_escape(clean_srv) + "' 2>&1") + " || true";
			let ping_out = util.exec_cmd(ping_cmd);
			if (ping_out && index(ping_out, '(198.18.') < 0 && index(ping_out, '(198.19.') < 0) {
				let pm = match(ping_out, /time=([0-9\.]+)\s*ms/);
				if (pm && pm[1]) {
					let d = int(pm[1]);
					return { tag: tag, delay: (d > 0 ? d : 1) };
				}
			}
		}

		// Method 3: Fallback to TCP connect check via curl (BusyBox nc lacks -z/-w)
		if (port) {
			let tcp_dt = tcp_curl_direct(clean_srv, port);
			if (tcp_dt > 0) {
				return { tag: tag, delay: tcp_dt };
			}
		}
	}

	return {
		tag: tag,
		delay: -1
	};
};

export function test_dns(domain, server_type) {
	let target_domain = trim(domain || 'google.com');
	target_domain = replace(target_domain, /^[a-zA-Z]+:\/\//, '');
	target_domain = replace(target_domain, /\/.*$/, '');
	target_domain = replace(target_domain, /:[0-9]+$/, '');
	target_domain = trim(target_domain);
	if (length(target_domain) === 0) target_domain = 'google.com';
	if (!util.is_safe_host(target_domain)) {
		return {
			success: false,
			domain: target_domain,
			server: '',
			latency: 0,
			ips: [],
			route_type: 'remote',
			error: 'Invalid domain or IP address',
			raw: ''
		};
	}

	let port = '6450';
	let ip_server = '127.0.0.1';
	let server_label = 'Sing-box Core DNS (127.0.0.1:6450)';

	if (server_type === 'dnsmasq' || server_type === 'system') {
		port = '53';
		ip_server = '127.0.0.1';
		server_label = 'Router Dnsmasq (127.0.0.1:53)';
	} else if (server_type === 'wan' || server_type === 'direct') {
		ip_server = detect_wan_dns();
		port = '53';
		server_label = 'Direct WAN Gateway (' + ip_server + ':53)';
	}

	let raw_ns = "nslookup -port=" + port + " '" + util.sh_escape(target_domain) + "' " + ip_server;
	let cmd = (server_type === 'wan' || server_type === 'direct') ? direct_cmd(raw_ns) : raw_ns;
	let t0_ms = now_ms();
	let out = util.exec_cmd(cmd);
	let duration_ms = now_ms() - t0_ms;
	if (duration_ms <= 0) duration_ms = 5;

	let ips = [];
	let is_blocked = false;
	let is_refused = (index(out, 'REFUSED') >= 0 || index(out, 'NXDOMAIN') >= 0);
	let lines = split(out, '\n');
	for (let line in lines) {
		let l = trim(line);
		let m_a = match(l, /^Address:\s*([0-9a-fA-F.:]+)/);
		if (m_a && length(m_a) > 1) {
			let addr = m_a[1];
			if (addr !== ip_server && index(addr, ip_server + ':') < 0) {
				push(ips, addr);
				if (addr === '0.0.0.0' || addr === '::' || addr === '127.0.0.1') {
					is_blocked = true;
				}
			}
		}
	}

	let is_ad_domain = match(target_domain, /(ads|analytics|tracker|adservice|doubleclick|google-analytics|yektanet|tapsell|mediaad|sabavision|applovin|unityads|googlesyndication|googletagmanager|googleadservices|admob|taboola|outbrain)/);
	if (is_refused && is_ad_domain) {
		is_blocked = true;
	}

	let is_iran = match(target_domain, /(\.ir$|varzesh3|digikala|aparat|snapp|divar|torob|shaparak|tejarat|bank)/);
	let route_type = 'remote';
	if (is_blocked) {
		route_type = 'adblock';
	} else if (is_iran || server_type === 'wan' || server_type === 'direct') {
		route_type = 'direct';
	}

	let success = (length(ips) > 0 || is_blocked) && index(out, 'Connection refused') < 0 && index(out, 'timed out') < 0;

	return {
		success: success,
		domain: target_domain,
		server: server_label,
		latency: duration_ms,
		ips: ips,
		route_type: route_type,
		raw: out
	};
};

export function get_egress_info() {
	let st = get_service_status();
	let mixed_port = uci_get_opt('main', 'mixed_port', '2080');
	let wan_dns = detect_wan_dns();
	let wan_if = trim(util.exec_cmd("ip -4 route show table main default 2>/dev/null | awk '{for(i=1;i<=NF;i++) if($i==\"dev\" && $(i+1)!=\"tun0\"){print $(i+1); exit}}'"));
	let wan_if_flag = (length(wan_if) > 0 && match(wan_if, /^[A-Za-z0-9._-]+$/)) ? (' --interface ' + wan_if + ' ') : ' ';

	let parse_geo = function(raw_str) {
		let s = trim('' + (raw_str || ''));
		if (length(s) === 0) return { ok: false, ip: '', country: '', city: '', org: '', asn: '' };
		try {
			let obj = json(s);
			if (type(obj) === 'object' && obj.ip) {
				let cc = trim('' + (obj.country_code || obj.country || ''));
				let cname = trim('' + (obj.country || cc));
				let city = trim('' + (obj.city || ''));
				let org = trim('' + (obj.org || ''));
				let asn = '';
				if (type(obj.connection) === 'object') {
					let cisp = trim('' + (obj.connection.isp || obj.connection.org || ''));
					if (length(cisp) > 0) org = cisp;
					if (obj.connection.asn) asn = 'AS' + obj.connection.asn;
				}
				return {
					ok: true,
					ip: trim('' + obj.ip),
					country: cname,
					city: city,
					org: org,
					asn: asn
				};
			}
		} catch (e) {}
		if (match(s, /^[0-9a-fA-F.:]+$/)) {
			return { ok: true, ip: s, country: '', city: '', org: '', asn: '' };
		}
		return { ok: false, ip: '', country: '', city: '', org: '', asn: '' };
	};

	let wan_resolve_arg = '';
	let wan_target = 'https://ipwho.is/';
	let wan_ip_hint = resolve_wan_ip('ipwho.is');
	if (length(wan_ip_hint) > 0) {
		wan_resolve_arg = " --resolve 'ipwho.is:443:" + wan_ip_hint + "' ";
	} else {
		let wan_ip_hint2 = resolve_wan_ip('api4.ipify.org');
		if (length(wan_ip_hint2) > 0) {
			wan_resolve_arg = " --resolve 'api4.ipify.org:443:" + wan_ip_hint2 + "' ";
			wan_target = 'https://api4.ipify.org';
		}
	}
	let fb_resolve_arg = direct_resolve_flag('api4.ipify.org', 443);

	let px_arg = internal_proxy_curl_arg();
	let shell_cmd = "rm -f /tmp/sb_eg_v4 /tmp/sb_eg_v4_fb /tmp/sb_eg_v6 /tmp/sb_eg_wan /tmp/sb_eg_wan_fb; ";
	if (st.running) {
		shell_cmd += "(curl -s -4" + px_arg + "--connect-timeout 3 --max-time 4 'https://ipwho.is/' > /tmp/sb_eg_v4 2>/dev/null; " +
			"if ! grep -qE '\"success\"[[:space:]]*:[[:space:]]*true' /tmp/sb_eg_v4 2>/dev/null; then " +
			"curl -s -4" + px_arg + "--connect-timeout 3 --max-time 4 'https://ipinfo.io/json' > /tmp/sb_eg_v4_fb 2>/dev/null; " +
			"if grep -qE '\"ip\"[[:space:]]*:' /tmp/sb_eg_v4_fb 2>/dev/null; then mv /tmp/sb_eg_v4_fb /tmp/sb_eg_v4; " +
			"else curl -s -4" + px_arg + "--connect-timeout 2 --max-time 3 'https://api4.ipify.org' > /tmp/sb_eg_v4 2>/dev/null; fi; fi) & P1=$!; ";
		shell_cmd += "(curl -s -6" + px_arg + "--connect-timeout 3 --max-time 4 'https://api6.ipify.org' > /tmp/sb_eg_v6 2>/dev/null; " +
			"[ -s /tmp/sb_eg_v6 ] || curl -s -6" + px_arg + "--connect-timeout 2 --max-time 3 'https://ifconfig.co/ip' > /tmp/sb_eg_v6 2>/dev/null) & P2=$!; ";
	}
	let wan_curl_1 = direct_cmd("curl -s -4 --noproxy '*'" + wan_if_flag + wan_resolve_arg + "--connect-timeout 3 --max-time 4 '" + wan_target + "' 2>/dev/null");
	let wan_curl_2 = direct_cmd("curl -s -4 --noproxy '*'" + wan_if_flag + fb_resolve_arg + "--connect-timeout 2 --max-time 3 'https://api4.ipify.org' 2>/dev/null");
	shell_cmd += "(" + wan_curl_1 + " > /tmp/sb_eg_wan; " +
		"if [ ! -s /tmp/sb_eg_wan ] || ! grep -qE '\"success\"[[:space:]]*:[[:space:]]*true|[0-9]+\\.[0-9]+\\.[0-9]+\\.[0-9]+' /tmp/sb_eg_wan 2>/dev/null; then " +
		wan_curl_2 + " > /tmp/sb_eg_wan_fb && mv /tmp/sb_eg_wan_fb /tmp/sb_eg_wan; fi) & P3=$!; ";
	shell_cmd += "wait $P1 $P2 $P3 2>/dev/null || true";
	util.exec_cmd(shell_cmd);

	let proxy_v4 = parse_geo(util.read_file('/tmp/sb_eg_v4'));
	let raw_v6 = trim(util.read_file('/tmp/sb_eg_v6') || '');
	let proxy_v6 = { ok: false, ip: '', country: '', city: '', org: '', asn: '' };
	if (st.running && match(raw_v6, /^[0-9a-fA-F:]+$/) && index(raw_v6, ':') >= 0) {
		proxy_v6 = parse_geo(util.exec_cmd("curl -s -4" + px_arg + "--connect-timeout 2 --max-time 3 'https://ipwho.is/" + raw_v6 + "' 2>/dev/null"));
		if (!proxy_v6.ok) {
			proxy_v6 = { ok: true, ip: raw_v6, country: '', city: '', org: '', asn: '' };
		}
	}
	let direct_v4 = parse_geo(util.read_file('/tmp/sb_eg_wan'));
	util.exec_cmd('rm -f /tmp/sb_eg_v4 /tmp/sb_eg_v4_fb /tmp/sb_eg_v6 /tmp/sb_eg_wan /tmp/sb_eg_wan_fb');
	if (st.running) {
		util.exec_cmd('mkdir -p /tmp/singbox');
		util.write_json('/tmp/singbox/proxy_v6_cap.json', {
			node: uci_get_opt('main', 'current_node', 'auto'),
			has_v6: proxy_v6.ok,
			ts: time()
		});
	}

	return {
		success: true,
		running: st.running,
		active_node: st.resolved_node || st.active_node || st.mode,
		proxy_v4: proxy_v4,
		proxy_v6: proxy_v6,
		direct_v4: direct_v4
	};
};

export function run_speed_test(route_type, streams, target) {
	let mode = (route_type === 'direct') ? 'direct' : 'proxy';
	let n_streams = (int(streams || 1) >= 4) ? 4 : 1;
	let avail_mb = get_mem_avail_mb();
	if (avail_mb > 0 && avail_mb < 32) {
		return { success: false, error: 'Insufficient free RAM (<32MB) for speed test' };
	}
	let ul_mb = (n_streams >= 4) ? 5 : 10;
	if (avail_mb > 0 && avail_mb < 96) {
		n_streams = 1;
		ul_mb = 2;
	} else if (avail_mb > 0 && avail_mb < 192) {
		if (n_streams > 2) n_streams = 2;
		ul_mb = 3;
	}
	let tgt = trim(target || 'cachefly');
	let dl_url = 'https://cachefly.cachefly.net/100mb.test';
	if (tgt === 'google') {
		dl_url = 'https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb';
	} else if (tgt === 'ovh') {
		dl_url = 'https://proof.ovh.net/files/100Mb.dat';
	}

	if (mode === 'proxy') {
		let st = get_service_status();
		if (!st.running) {
			return { success: false, error: 'Sing-box proxy is not running. Start core or select Direct WAN.' };
		}
	}

	let proxy_arg = (mode === 'proxy') ? internal_proxy_curl_arg() : " --noproxy '*' ";
	let dl_res_flag = (mode === 'direct') ? direct_resolve_flag(dl_url, 443) : ' ';
	let ul_res_flag = (mode === 'direct') ? direct_resolve_flag('https://speed.cloudflare.com/__up', 443) : ' ';
	let dl_inner = "curl -s -k" + dl_res_flag + proxy_arg + "--connect-timeout 5 --max-time 5 -w '%{http_code} %{size_download}\\n' -o /dev/null '" + dl_url + "' 2>/dev/null";
	let dl_step = (mode === 'direct') ? direct_cmd(dl_inner) : dl_inner;
	let dl_cmd = "rm -f /tmp/sb_spd_d_*; PIDS=''; T0=$(awk '{print $1}' /proc/uptime); " +
		"i=1; while [ $i -le " + n_streams + " ]; do " +
		dl_step + " > /tmp/sb_spd_d_$i & " +
		"PIDS=\"$PIDS $!\"; i=$((i+1)); done; " +
		"for p in $PIDS; do wait $p 2>/dev/null; done; " +
		"T1=$(awk '{print $1}' /proc/uptime); " +
		"awk -v t0=\"$T0\" -v t1=\"$T1\" '{c=$1; b+=$2} END{dt=t1-t0; if(dt<=0)dt=0.01; printf \"%s %.0f %.2f\\n\", c, b, dt}' /tmp/sb_spd_d_*; " +
		"rm -f /tmp/sb_spd_d_*";

	let parse_bench_ms = function(raw_str) {
		let cols = split(trim(raw_str || ''), /\s+/);
		let code = cols[0] || '000';
		let bytes = int(cols[1] || '0');
		let sec_s = cols[2] || '1.00';
		let dp = split(sec_s, '.');
		let ms = int(dp[0] || '1') * 1000 + int(substr((dp[1] || '0') + '00', 0, 2)) * 10;
		if (ms <= 0) ms = 1000;
		let tenths = int((bytes * 8) / (ms * 100));
		let mb_tenths = int((bytes * 10) / 1048576);
		return {
			code: code,
			bytes: bytes,
			sec: sec_s,
			mbps: sprintf('%d.%d', int(tenths / 10), tenths % 10),
			mb: sprintf('%d.%d', int(mb_tenths / 10), mb_tenths % 10)
		};
	};

	let dl_res = parse_bench_ms(util.exec_cmd(dl_cmd));
	if (dl_res.bytes === 0 && mode === 'direct') {
		let dl_inner_v4 = replace(dl_inner, 'curl -s -k', 'curl -4 -s -k');
		let dl_v4_cmd = replace(dl_cmd, dl_step, direct_cmd(dl_inner_v4));
		dl_res = parse_bench_ms(util.exec_cmd(dl_v4_cmd));
	}

	let ul_inner = "curl -s -k" + ul_res_flag + proxy_arg + "-X POST --data-binary @/tmp/sb_spd_up.bin --connect-timeout 5 --max-time 5 -w '%{http_code} %{size_upload}\\n' -o /dev/null 'https://speed.cloudflare.com/__up' 2>/dev/null";
	let ul_step = (mode === 'direct') ? direct_cmd(ul_inner) : ul_inner;
	let ul_cmd = "rm -f /tmp/sb_spd_u_* /tmp/sb_spd_up.bin; dd if=/dev/zero bs=1M count=" + ul_mb + " of=/tmp/sb_spd_up.bin 2>/dev/null; chmod 644 /tmp/sb_spd_up.bin 2>/dev/null || true; " +
		"PIDS=''; T0=$(awk '{print $1}' /proc/uptime); " +
		"i=1; while [ $i -le " + n_streams + " ]; do " +
		ul_step + " > /tmp/sb_spd_u_$i & " +
		"PIDS=\"$PIDS $!\"; i=$((i+1)); done; " +
		"for p in $PIDS; do wait $p 2>/dev/null; done; " +
		"T1=$(awk '{print $1}' /proc/uptime); " +
		"awk -v t0=\"$T0\" -v t1=\"$T1\" '{c=$1; b+=$2} END{dt=t1-t0; if(dt<=0)dt=0.01; printf \"%s %.0f %.2f\\n\", c, b, dt}' /tmp/sb_spd_u_*; " +
		"rm -f /tmp/sb_spd_u_* /tmp/sb_spd_up.bin";

	let ul_res = parse_bench_ms(util.exec_cmd(ul_cmd));

	return {
		success: (dl_res.bytes > 0 || ul_res.bytes > 0),
		route_type: mode,
		streams: n_streams,
		target: tgt,
		dl_mbps: dl_res.mbps,
		ul_mbps: ul_res.mbps,
		dl_mb: dl_res.mb,
		ul_mb: ul_res.mb,
		dl_sec: dl_res.sec,
		ul_sec: ul_res.sec,
		dl_code: dl_res.code,
		ul_code: ul_res.code
	};
};

export function get_logs(lines_count) {
	let num = int(lines_count || 100);
	if (num < 1) num = 100;
	if (num > 2000) num = 2000;
	if (util.file_exists('/var/log/singbox.log')) {
		let tail_logs = util.exec_cmd('tail -n ' + num + ' /var/log/singbox.log 2>/dev/null');
		return split(tail_logs, '\n');
	}
	let sys_logs = util.exec_cmd('logread -e sing-box -l ' + num);
	return split(sys_logs, '\n');
};

export function get_connections() {
	let meta = get_clash_runtime_meta();
	let auth = clash_auth_flag(meta.secret);
	let raw = util.exec_cmd('curl -s -m 2' + auth + 'http://127.0.0.1:' + meta.port + '/connections 2>/dev/null');
	if (!raw || length(trim(raw)) === 0) {
		return {
			success: false,
			running: false,
			total: 0,
			upload_total: 0,
			download_total: 0,
			connections: []
		};
	}

	let parsed = null;
	try {
		parsed = json(raw);
	} catch (e) {
		return {
			success: false,
			running: true,
			error: 'Invalid Clash API response',
			total: 0,
			upload_total: 0,
			download_total: 0,
			connections: []
		};
	}

	let list = (parsed && type(parsed.connections) === 'array') ? parsed.connections : [];
	let items = [];
	for (let c in list) {
		if (!c) continue;
		let meta = (type(c.metadata) === 'object') ? c.metadata : {};
		let dst_host = trim('' + (meta.host || ''));
		let dst_ip = trim('' + (meta.destinationIP || ''));
		let dst_port = trim('' + (meta.destinationPort || ''));
		let dst = (length(dst_host) > 0 ? dst_host : dst_ip) + (length(dst_port) > 0 ? (':' + dst_port) : '');
		let src_ip = trim('' + (meta.sourceIP || ''));
		let src_port = trim('' + (meta.sourcePort || ''));
		let src = src_ip + (length(src_port) > 0 ? (':' + src_port) : '');

		let chain_str = '';
		if (type(c.chains) === 'array') {
			let clen = length(c.chains);
			for (let idx = clen - 1; idx >= 0; idx--) {
				chain_str += (length(chain_str) > 0 ? ' -> ' : '') + ('' + c.chains[idx]);
			}
		}

		let up_b = int(c.upload || 0);
		let dl_b = int(c.download || 0);
		push(items, {
			id: '' + (c.id || ''),
			src: src,
			dst: dst,
			network: '' + (meta.network || ''),
			type: '' + (meta.type || ''),
			rule: '' + (c.rule || ''),
			chains: chain_str,
			upload: up_b,
			download: dl_b,
			start: '' + (c.start || '')
		});
	}

	sort(items, function(a, b) {
		return (b.download + b.upload) - (a.download + a.upload);
	});
	if (length(items) > 60) {
		items = slice(items, 0, 60);
	}

	return {
		success: true,
		running: true,
		total: length(list),
		upload_total: int(parsed.uploadTotal || 0),
		download_total: int(parsed.downloadTotal || 0),
		connections: items
	};
};

export function close_connection(id) {
	let target_id = trim('' + (id || ''));
	let meta = get_clash_runtime_meta();
	let auth = clash_auth_flag(meta.secret);
	if (target_id === 'all') {
		util.exec_cmd('curl -s -m 2' + auth + '-X DELETE http://127.0.0.1:' + meta.port + '/connections 2>/dev/null');
		return { success: true, closed: 'all' };
	}
	if (length(target_id) === 0 || !match(target_id, /^[A-Za-z0-9_-]+$/)) {
		return { success: false, error: 'Invalid connection ID' };
	}
	let code = trim(util.exec_cmd("curl -s -o /dev/null -w '%{http_code}' -m 2" + auth + "-X DELETE http://127.0.0.1:" + meta.port + "/connections/" + target_id + " 2>/dev/null"));
	return {
		success: (substr(code, 0, 1) === '2'),
		id: target_id,
		code: code
	};
};
