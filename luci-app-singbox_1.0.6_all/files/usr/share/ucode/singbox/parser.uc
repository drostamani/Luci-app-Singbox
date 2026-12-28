import * as util from 'singbox.util';

export function normalize_hy2_server_ports(raw_ports, fallback_port) {
	let res = [];
	let items = [];
	if (type(raw_ports) === 'array') {
		items = raw_ports;
	} else if (raw_ports !== null && raw_ports !== false && length('' + raw_ports) > 0) {
		items = ['' + raw_ports];
	}
	for (let item in items) {
		if (item === null || item === false) continue;
		let parts = split('' + item, ',');
		for (let part in parts) {
			let tok = trim(part);
			if (length(tok) === 0) continue;
			tok = replace(tok, /\s*[-:]\s*/g, ':');
			if (match(tok, /^[0-9]+$/)) {
				let pnum = int(tok);
				if (pnum >= 1 && pnum <= 65535) push(res, pnum + ':' + pnum);
			} else if (match(tok, /^[0-9]+:[0-9]+$/)) {
				let rp = split(tok, ':');
				let p1 = int(rp[0]);
				let p2 = int(rp[1]);
				if (p1 >= 1 && p2 >= p1 && p2 <= 65535) push(res, p1 + ':' + p2);
			}
		}
	}
	if (length(res) === 0) {
		let fb = int(fallback_port || 0);
		if (fb > 0) push(res, fb + ':' + fb);
	}
	return res;
};

export function parse_hy2_mbps(raw_val) {
	if (raw_val === null || raw_val === false || raw_val === true) return 0;
	let t = type(raw_val);
	if (t === 'int' || t === 'double') {
		let v = int(raw_val);
		if (t === 'double') {
			let rem = raw_val - v;
			if (rem >= 0.5) v = v + 1;
		}
		return v > 0 ? v : 0;
	}
	let s = trim(replace(lc('' + raw_val), /\+/g, ' '));
	if (length(s) === 0) return 0;
	let m = match(s, /^([0-9]+(\.[0-9]+)?)\s*([a-z\/]*)$/);
	if (!m || !m[1]) return 0;

	let num_parts = split(m[1], '.');
	let whole = int(num_parts[0] || '0');
	let frac_str = num_parts[1] || '';
	let frac_num = 0;
	let frac_div = 1;
	if (length(frac_str) > 0) {
		let f_cut = length(frac_str) > 4 ? substr(frac_str, 0, 4) : frac_str;
		frac_num = int(f_cut);
		for (let i = 0; i < length(f_cut); i++) frac_div = frac_div * 10;
	}

	let unit = m[3] || '';
	if (unit === '' || unit === 'm' || unit === 'mb' || unit === 'mbps' || unit === 'mbit' || unit === 'mbits' || unit === 'mb/s' || unit === 'mbit/s') {
		let mbps = whole;
		if (frac_div > 1 && (frac_num * 2) >= frac_div) mbps = mbps + 1;
		return mbps > 0 ? mbps : 0;
	}
	if (unit === 'g' || unit === 'gb' || unit === 'gbps' || unit === 'gbit' || unit === 'gbits' || unit === 'gb/s' || unit === 'gbit/s') {
		let mbps = whole * 1000 + int((frac_num * 1000 + int(frac_div / 2)) / frac_div);
		return mbps > 0 ? mbps : 0;
	}
	if (unit === 't' || unit === 'tb' || unit === 'tbps' || unit === 'tbit' || unit === 'tbits' || unit === 'tb/s' || unit === 'tbit/s') {
		let mbps = whole * 1000000 + int((frac_num * 1000000 + int(frac_div / 2)) / frac_div);
		return mbps > 0 ? mbps : 0;
	}
	if (unit === 'k' || unit === 'kb' || unit === 'kbps' || unit === 'kbit' || unit === 'kbits' || unit === 'kb/s' || unit === 'kbit/s') {
		let mbps = int((whole + 500) / 1000);
		return mbps > 0 ? mbps : 0;
	}
	if (unit === 'b' || unit === 'bps' || unit === 'bit' || unit === 'bits' || unit === 'b/s' || unit === 'bit/s') {
		let mbps = int((whole + 500000) / 1000000);
		return mbps > 0 ? mbps : 0;
	}
	return 0;
};

function get_hy2_param_ci(obj, names) {
	if (type(obj) !== 'object') return null;
	for (let name in names) {
		if (obj[name] !== null && obj[name] !== '') return obj[name];
	}
	for (let k in keys(obj)) {
		let lk = lc(k);
		for (let name in names) {
			if (lk === name && obj[k] !== null && obj[k] !== '') return obj[k];
		}
	}
	return null;
};

export function sanitize_hy2_bandwidth(ob, src) {
	if (type(ob) !== 'object') return;
	let source = (type(src) === 'object') ? src : ob;
	let up_v = parse_hy2_mbps(get_hy2_param_ci(source, ['up_mbps', 'upmbps', 'up']));
	let down_v = parse_hy2_mbps(get_hy2_param_ci(source, ['down_mbps', 'downmbps', 'down']));
	if (up_v > 0) ob.up_mbps = up_v;
	else delete ob.up_mbps;
	if (down_v > 0) ob.down_mbps = down_v;
	else delete ob.down_mbps;
	delete ob.upmbps;
	delete ob.downmbps;
	delete ob.up;
	delete ob.down;
};

export function build_mixed_inbound(options) {
	let opts = options || {};
	let mport = (opts.mixed_port && int(opts.mixed_port) > 0) ? int(opts.mixed_port) : 2080;
	let lan_access = (opts.mixed_lan_access !== false && opts.mixed_lan_access !== 0 && opts.mixed_lan_access !== '0');
	let ib = {
		type: 'mixed',
		tag: 'mixed-in',
		listen: lan_access ? '::' : '127.0.0.1',
		listen_port: mport
	};
	let mu = trim('' + (opts.mixed_user || ''));
	let mp = '' + (opts.mixed_pass || '');
	if (length(mu) > 0) {
		ib.users = [{ username: mu, password: mp }];
	}
	return ib;
};

function normalize_source_cidr(raw_ip) {
	let s = trim('' + (raw_ip || ''));
	if (length(s) === 0) return null;
	if (index(s, '/') >= 0) return s;
	if (index(s, ':') >= 0) return s + '/128';
	if (match(s, /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/)) return s + '/32';
	return null;
};

export function parse_device_ports_spec(raw_ports) {
	let s = trim('' + (raw_ports || ''));
	if (length(s) === 0) return { ok: true, ports: [], ranges: [] };
	let single_map = {};
	let single_list = [];
	let range_map = {};
	let range_list = [];
	for (let tok in split(s, /[,;\s]+/)) {
		let t = trim('' + tok);
		if (length(t) === 0) continue;
		if (match(t, /^[0-9]+$/)) {
			let p = int(t);
			if (p < 1 || p > 65535) return { ok: false, error: 'Port out of range (1-65535): ' + t, ports: [], ranges: [] };
			if (!single_map[p]) {
				single_map[p] = true;
				push(single_list, p);
			}
			continue;
		}
		let rm = match(t, /^([0-9]+)[:-]([0-9]+)$/);
		if (rm && length(rm) >= 3) {
			let p1 = int(rm[1]);
			let p2 = int(rm[2]);
			if (p1 < 1 || p2 > 65535 || p1 > p2) {
				return { ok: false, error: 'Invalid port range: ' + t, ports: [], ranges: [] };
			}
			if (p1 === p2) {
				if (!single_map[p1]) {
					single_map[p1] = true;
					push(single_list, p1);
				}
			} else {
				let rk = p1 + ':' + p2;
				if (!range_map[rk]) {
					range_map[rk] = true;
					push(range_list, rk);
				}
			}
			continue;
		}
		return { ok: false, error: 'Invalid port token: ' + t, ports: [], ranges: [] };
	}
	return { ok: true, ports: single_list, ranges: range_list };
};

function normalize_device_rule(dr) {
	if (type(dr) !== 'object') return null;
	let pol = trim('' + (dr.policy || ''));
	let mode = lc(trim('' + (dr.mode || '')));
	let node = trim('' + (dr.node || ''));
	let port_mode = lc(trim('' + (dr.port_mode || 'all')));
	let ports = trim('' + (dr.ports || ''));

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
		mode: mode,
		node: node,
		port_mode: port_mode,
		ports: ports,
		ips: type(dr.ips) === 'array' ? dr.ips : []
	};
};

function cidr_prefix_weight(cidr) {
	let idx = index(cidr, '/');
	if (idx < 0) return 128;
	let plen = int(substr(cidr, idx + 1));
	return (index(cidr, ':') >= 0) ? plen : (plen + 96);
};

function emit_device_rule_variants(target_arr, cidrs, net, pspec, outbound_tag, action_name) {
	let mk = function(extra_port, extra_range) {
		let r = { source_ip_cidr: cidrs };
		if (net && length(net) > 0) r.network = net;
		if (extra_port) r.port = extra_port;
		if (extra_range) r.port_range = extra_range;
		if (outbound_tag && length(outbound_tag) > 0) r.outbound = outbound_tag;
		if (action_name && length(action_name) > 0) r.action = action_name;
		return r;
	};
	let has_p = pspec && type(pspec.ports) === 'array' && length(pspec.ports) > 0;
	let has_r = pspec && type(pspec.ranges) === 'array' && length(pspec.ranges) > 0;
	if (!has_p && !has_r) {
		push(target_arr, mk(null, null));
		return;
	}
	if (has_p) push(target_arr, mk(pspec.ports, null));
	if (has_r) push(target_arr, mk(null, pspec.ranges));
};

export function inject_device_dns_rules(dns_rules, device_rules, meta) {
	if (type(dns_rules) !== 'array' || type(device_rules) !== 'array' || length(device_rules) === 0) {
		return dns_rules;
	}
	let m = meta || {};
	let direct_tag = trim('' + (m.direct_tag || 'direct-dns'));
	let remote_tag = trim('' + (m.remote_tag || 'remote-dns'));
	let fakeip_tag = trim('' + (m.fakeip_tag || ''));
	let has_ipv6 = (m.has_ipv6 === true);
	let ipv6_proxy = (m.ipv6_proxy === true);
	let allow_proxy_v6 = (m.allow_proxy_v6 === true);

	let block_cidrs = [];
	let direct_cidrs = [];
	let global_cidrs = [];
	let seen_cidr = {};

	let norm_list = [];
	for (let raw_dr in device_rules) {
		let nd = normalize_device_rule(raw_dr);
		if (!nd || nd.mode === 'default' || length(nd.ips) === 0) continue;
		let max_w = 0;
		let cidrs = [];
		for (let raw_ip in nd.ips) {
			let c = normalize_source_cidr(raw_ip);
			if (c) {
				let w = cidr_prefix_weight(c);
				if (w > max_w) max_w = w;
				push(cidrs, c);
			}
		}
		if (length(cidrs) === 0) continue;
		nd.cidrs = cidrs;
		nd.weight = max_w;
		push(norm_list, nd);
	}
	sort(norm_list, function(a, b) { return (b.weight || 0) - (a.weight || 0); });

	for (let nd in norm_list) {
		if (nd.port_mode !== 'all') continue;
		let uniq = [];
		for (let c in nd.cidrs) {
			if (!seen_cidr[c]) {
				seen_cidr[c] = true;
				push(uniq, c);
			}
		}
		if (length(uniq) === 0) continue;
		if (nd.mode === 'block') {
			for (let c in uniq) push(block_cidrs, c);
		} else if (nd.mode === 'direct') {
			for (let c in uniq) push(direct_cidrs, c);
		} else if (nd.mode === 'global') {
			for (let c in uniq) push(global_cidrs, c);
		}
	}

	if (length(block_cidrs) === 0 && length(direct_cidrs) === 0 && length(global_cidrs) === 0) {
		return dns_rules;
	}

	let inject_dns = [];
	if (length(block_cidrs) > 0) {
		push(inject_dns, { source_ip_cidr: block_cidrs, action: 'predefined', rcode: 'REFUSED' });
	}
	if (length(direct_cidrs) > 0) {
		if (ipv6_proxy && !has_ipv6) {
			push(inject_dns, { source_ip_cidr: direct_cidrs, query_type: ['AAAA'], action: 'predefined', rcode: 'NOERROR' });
		}
		push(inject_dns, { source_ip_cidr: direct_cidrs, server: direct_tag });
	}
	if (length(global_cidrs) > 0) {
		if (ipv6_proxy && !allow_proxy_v6) {
			push(inject_dns, { source_ip_cidr: global_cidrs, query_type: ['AAAA'], action: 'predefined', rcode: 'NOERROR' });
		}
		if (length(fakeip_tag) > 0) {
			push(inject_dns, { source_ip_cidr: global_cidrs, query_type: allow_proxy_v6 ? ['A', 'AAAA'] : ['A'], server: fakeip_tag });
		}
		push(inject_dns, { source_ip_cidr: global_cidrs, server: remote_tag });
	}

	let is_sys_dns_rule = function(dr) {
		if (!dr) return false;
		if (dr.server === 'ntp-dns') return true;
		if (dr.domain && type(dr.domain) === 'array' && index(dr.domain, 'use-application-dns.net') >= 0) return true;
		if (dr.domain_suffix && type(dr.domain_suffix) === 'array' && index(dr.domain_suffix, 'pool.ntp.org') >= 0) return true;
		if (dr.rule_set && (dr.action === 'predefined' || dr.action === 'reject')) {
			let rs = type(dr.rule_set) === 'array' ? dr.rule_set : [dr.rule_set];
			for (let t in rs) {
				if (t && (index('' + t, 'ads') >= 0 || index('' + t, '-ad') >= 0)) return true;
			}
		}
		if (dr.action === 'predefined' && type(dr.query_type) === 'array' && index(dr.query_type, 'AAAA') >= 0 && !dr.domain && !dr.domain_suffix && !dr.rule_set && !dr.source_ip_cidr) {
			return true;
		}
		return false;
	};

	let last_sys = -1;
	for (let i = 0; i < length(dns_rules); i++) {
		if (is_sys_dns_rule(dns_rules[i])) last_sys = i;
		else break;
	}

	let out = [];
	if (last_sys < 0) {
		for (let r in inject_dns) push(out, r);
	}
	for (let i = 0; i < length(dns_rules); i++) {
		push(out, dns_rules[i]);
		if (i === last_sys) {
			for (let r in inject_dns) push(out, r);
		}
	}
	return out;
};

export function inject_device_route_rules(rules, device_rules, valid_tags, default_proxy_tag) {
	if (type(rules) !== 'array' || type(device_rules) !== 'array' || length(device_rules) === 0) {
		return rules;
	}
	let proxy_tag = (default_proxy_tag && (!valid_tags || valid_tags[default_proxy_tag])) ? default_proxy_tag : 'proxy';
	let norm_list = [];
	for (let raw_dr in device_rules) {
		let nd = normalize_device_rule(raw_dr);
		if (!nd || nd.mode === 'default' || length(nd.ips) === 0) continue;
		let cidrs = [];
		let seen_local = {};
		let max_w = 0;
		for (let raw_ip in nd.ips) {
			let c = normalize_source_cidr(raw_ip);
			if (c && !seen_local[c]) {
				seen_local[c] = true;
				let w = cidr_prefix_weight(c);
				if (w > max_w) max_w = w;
				push(cidrs, c);
			}
		}
		if (length(cidrs) === 0) continue;
		nd.cidrs = cidrs;
		nd.weight = max_w;
		push(norm_list, nd);
	}
	if (length(norm_list) === 0) return rules;
	sort(norm_list, function(a, b) { return (b.weight || 0) - (a.weight || 0); });

	let pre_rules = [];
	let mid_rules = [];
	let post_rules = [];

	for (let nd in norm_list) {
		let cidrs = nd.cidrs;
		let pm = nd.port_mode;
		let pspec = null;
		if (pm === 'web_only') {
			pm = 'only_ports';
			pspec = { ports: [80, 443], ranges: [] };
		} else if (pm === 'only_ports' || pm === 'bypass_ports') {
			let parsed_p = parse_device_ports_spec(nd.ports);
			if (parsed_p.ok && (length(parsed_p.ports) > 0 || length(parsed_p.ranges) > 0)) {
				pspec = parsed_p;
			} else {
				pm = 'all';
			}
		}

		if (nd.mode === 'block') {
			if (pm === 'tcp_only') emit_device_rule_variants(pre_rules, cidrs, 'tcp', null, null, 'reject');
			else if (pm === 'udp_only') emit_device_rule_variants(pre_rules, cidrs, 'udp', null, null, 'reject');
			else if (pm === 'only_ports') emit_device_rule_variants(pre_rules, cidrs, null, pspec, null, 'reject');
			else emit_device_rule_variants(pre_rules, cidrs, null, null, null, 'reject');
			continue;
		}

		if (nd.mode === 'direct') {
			if (pm === 'tcp_only') emit_device_rule_variants(pre_rules, cidrs, 'tcp', null, 'direct', null);
			else if (pm === 'udp_only') emit_device_rule_variants(pre_rules, cidrs, 'udp', null, 'direct', null);
			else if (pm === 'only_ports') emit_device_rule_variants(pre_rules, cidrs, null, pspec, 'direct', null);
			else emit_device_rule_variants(pre_rules, cidrs, null, null, 'direct', null);
			continue;
		}

		let target_ob = (length(nd.node) > 0 && (!valid_tags || valid_tags[nd.node])) ? nd.node : proxy_tag;
		if (valid_tags && !valid_tags[target_ob]) continue;
		let dest_band = (nd.mode === 'global') ? mid_rules : post_rules;

		if (pm === 'tcp_only') {
			emit_device_rule_variants(pre_rules, cidrs, 'udp', null, 'direct', null);
			emit_device_rule_variants(dest_band, cidrs, 'tcp', null, target_ob, null);
		} else if (pm === 'udp_only') {
			emit_device_rule_variants(pre_rules, cidrs, 'tcp', null, 'direct', null);
			emit_device_rule_variants(dest_band, cidrs, 'udp', null, target_ob, null);
		} else if (pm === 'bypass_ports') {
			emit_device_rule_variants(pre_rules, cidrs, null, pspec, 'direct', null);
			emit_device_rule_variants(dest_band, cidrs, null, null, target_ob, null);
		} else if (pm === 'only_ports') {
			emit_device_rule_variants(dest_band, cidrs, null, pspec, target_ob, null);
			emit_device_rule_variants(dest_band, cidrs, null, null, 'direct', null);
		} else {
			emit_device_rule_variants(dest_band, cidrs, null, null, target_ob, null);
		}
	}

	if (length(pre_rules) === 0 && length(mid_rules) === 0 && length(post_rules) === 0) {
		return rules;
	}

	let has_rule_tag = function(r, prefix) {
		if (!r || !r.rule_set) return false;
		let arr = type(r.rule_set) === 'array' ? r.rule_set : [r.rule_set];
		for (let t in arr) {
			if (t && index('' + t, prefix) >= 0) return true;
		}
		return false;
	};
	let is_tail_rule = function(r, idx, total) {
		if (!r) return false;
		if (idx >= total - 2 && r.ip_version === 6 && r.action === 'reject' && !r.rule_set && !r.domain && !r.domain_suffix) return true;
		if (idx === total - 1 && r.outbound && !r.rule_set && !r.domain && !r.domain_suffix && !r.ip_cidr && !r.ip_is_private && !r.port && !r.protocol && !r.inbound && !r.source_ip_cidr) return true;
		return false;
	};
	let is_preamble_rule = function(r, idx, total) {
		if (!r || is_tail_rule(r, idx, total)) return false;
		if (r.inbound || r.port === 123 || r.port === 853 || r.action === 'sniff' || r.action === 'hijack-dns') return true;
		if (r.ip_is_private) return true;
		if (r.ip_cidr && type(r.ip_cidr) === 'array' && index(r.ip_cidr, '224.0.0.0/4') >= 0) return true;
		if (r.port === 443 && r.network === 'udp' && r.action === 'reject') return true;
		if (r.ip_version === 6 && r.action === 'reject') return true;
		if (r.domain_suffix && type(r.domain_suffix) === 'array' && index(r.domain_suffix, 'pool.ntp.org') >= 0) return true;
		return false;
	};

	let total = length(rules);
	let pre_after = -1;
	for (let i = 0; i < total; i++) {
		if (is_preamble_rule(rules[i], i, total)) pre_after = i;
	}
	let iran_idx = -1;
	for (let i = 0; i < total; i++) {
		if (has_rule_tag(rules[i], 'iran') || has_rule_tag(rules[i], '-ir')) {
			iran_idx = i;
			break;
		}
	}
	let tail_start = total;
	for (let i = total - 1; i >= 0; i--) {
		if (is_tail_rule(rules[i], i, total)) tail_start = i;
		else break;
	}
	let mid_before = (iran_idx >= 0) ? iran_idx : tail_start;
	if (mid_before <= pre_after) mid_before = pre_after + 1;
	if (tail_start < mid_before) tail_start = mid_before;

	let out = [];
	let pre_done = false;
	let mid_done = false;
	let post_done = false;
	if (pre_after < 0) {
		for (let pr in pre_rules) push(out, pr);
		pre_done = true;
	}
	for (let i = 0; i < total; i++) {
		if (!mid_done && i === mid_before) {
			for (let mr in mid_rules) push(out, mr);
			mid_done = true;
		}
		if (!post_done && i === tail_start) {
			for (let por in post_rules) push(out, por);
			post_done = true;
		}
		push(out, rules[i]);
		if (!pre_done && i === pre_after) {
			for (let pr in pre_rules) push(out, pr);
			pre_done = true;
		}
	}
	if (!pre_done) for (let pr in pre_rules) push(out, pr);
	if (!mid_done) for (let mr in mid_rules) push(out, mr);
	if (!post_done) for (let por in post_rules) push(out, por);
	return out;
};

export function resolve_memory_profile(mem_total_mb) {
	let mem_mb = int(mem_total_mb || 0);
	if (mem_mb <= 0) {
		let mem_raw = util.read_file('/proc/meminfo') || '';
		let mt = match(mem_raw, /MemTotal:\s*([0-9]+)\s*kB/);
		if (mt && mt[1]) mem_mb = int(int(mt[1]) / 1024);
	}
	if (mem_mb > 0 && mem_mb <= 64) {
		return { mem_mb: mem_mb, gc_percent: 50, memory_limit: '28m', dns_cache_capacity: 512, allow_heavy_ads: false };
	}
	if (mem_mb <= 0 || mem_mb <= 128) {
		return { mem_mb: mem_mb, gc_percent: 40, memory_limit: '48m', dns_cache_capacity: 2048, allow_heavy_ads: false };
	}
	if (mem_mb <= 256) {
		return { mem_mb: mem_mb, gc_percent: 60, memory_limit: '80m', dns_cache_capacity: 4096, allow_heavy_ads: false };
	}
	if (mem_mb <= 512) {
		return { mem_mb: mem_mb, gc_percent: 80, memory_limit: '110m', dns_cache_capacity: 8192, allow_heavy_ads: true };
	}
	if (mem_mb <= 1536) {
		return { mem_mb: mem_mb, gc_percent: 100, memory_limit: '180m', dns_cache_capacity: 8192, allow_heavy_ads: true };
	}
	if (mem_mb <= 1792) {
		return { mem_mb: mem_mb, gc_percent: 100, memory_limit: '256m', dns_cache_capacity: 8192, allow_heavy_ads: true };
	}
	return { mem_mb: mem_mb, gc_percent: 100, memory_limit: '512m', dns_cache_capacity: 8192, allow_heavy_ads: true };
};

export function resolve_srs_path(filename) {
	let tmp_path = '/tmp/singbox_rules/' + filename;
	if (util.file_exists(tmp_path)) return tmp_path;
	let etc_path = '/etc/singbox/rules/' + filename;
	if (util.file_exists(etc_path)) return etc_path;
	return null;
};

export function collect_ntp_domains(ntp_servers) {
	let seen = {};
	let domains = [];
	let defaults = ['pool.ntp.org', 'time.cloudflare.com', 'time.google.com', 'time.windows.com', 'time.apple.com'];
	let list = [];
	if (type(ntp_servers) === 'array') {
		for (let s in ntp_servers) push(list, s);
	}
	for (let d in defaults) push(list, d);
	for (let item in list) {
		let h = replace(trim('' + (item || '')), /:[0-9]+$/, '');
		if (length(h) === 0 || match(h, /^[0-9.]+$/) || index(h, ':') >= 0) continue;
		if (!seen[h]) {
			seen[h] = true;
			push(domains, h);
		}
	}
	return domains;
};

function strip_ipv6_brackets(host) {
	let h = trim('' + (host || ''));
	if (substr(h, 0, 1) === '[' && substr(h, length(h) - 1, 1) === ']') {
		return substr(h, 1, length(h) - 2);
	}
	return h;
}

function split_host_port(hostport) {
	let hp = replace(trim('' + (hostport || '')), /\/+$/, '');
	if (length(hp) === 0) return null;
	let host = '';
	let port = 0;
	if (substr(hp, 0, 1) === '[') {
		let rb = index(hp, ']');
		if (rb < 0) return null;
		host = substr(hp, 1, rb - 1);
		let rest_p = substr(hp, rb + 1);
		if (substr(rest_p, 0, 1) !== ':') return null;
		port = int(substr(rest_p, 1));
	} else {
		let cp = rindex(hp, ':');
		if (cp < 0) return null;
		host = substr(hp, 0, cp);
		port = int(substr(hp, cp + 1));
	}
	if (length(host) === 0 || port <= 0 || port > 65535) return null;
	return { host: host, port: port };
}

export function parse_vless_link(link) {
	let clean = trim(link);
	if (!util.starts_with(clean, 'vless://')) return null;
	let rest = substr(clean, 8);
	let tag = 'VLESS';
	let hash_pos = index(rest, '#');
	if (hash_pos >= 0) {
		tag = util.url_decode(substr(rest, hash_pos + 1));
		rest = substr(rest, 0, hash_pos);
	}
	let at_pos = index(rest, '@');
	if (at_pos < 0) return null;
	let uuid = util.url_decode(substr(rest, 0, at_pos));
	rest = substr(rest, at_pos + 1);

	let q_pos = index(rest, '?');
	let hostport = rest;
	let params = {};
	if (q_pos >= 0) {
		hostport = substr(rest, 0, q_pos);
		params = util.parse_query(substr(rest, q_pos + 1));
	}
	let hp = split_host_port(hostport);
	if (!hp) return null;
	let server = hp.host;
	let port = hp.port;

	let outbound = {
		type: 'vless',
		tag: tag,
		server: server,
		server_port: port,
		uuid: uuid
	};

	let security = params['security'] || 'none';
	if (security === 'tls' || security === 'reality') {
		let insec = lc(params['allowInsecure'] || params['insecure'] || '');
		outbound.tls = {
			enabled: true,
			server_name: params['sni'] || server,
			insecure: (insec === '1' || insec === 'true')
		};
		if (security === 'reality') {
			outbound.tls.reality = {
				enabled: true,
				public_key: params['pbk'] || '',
				short_id: params['sid'] || ''
			};
		}
		if (params['fp']) {
			outbound.tls.utls = {
				enabled: true,
				fingerprint: params['fp']
			};
		}
	}

	let flow = params['flow'];
	if (flow) outbound.flow = flow;

	let transport_type = params['type'] || 'tcp';
	if (transport_type === 'ws') {
		outbound.transport = {
			type: 'ws',
			path: params['path'] || '/',
			headers: {}
		};
		if (params['host']) outbound.transport.headers['Host'] = params['host'];
	} else if (transport_type === 'grpc') {
		outbound.transport = {
			type: 'grpc',
			service_name: params['serviceName'] || ''
		};
	}

	return outbound;
};

export function parse_vmess_link(link) {
	let clean = trim(link);
	if (!util.starts_with(clean, 'vmess://')) return null;
	let b64 = substr(clean, 8);
	let raw = util.b64_safe_decode(b64);
	if (!raw) return null;
	let v = null;
	try {
		v = json(raw);
	} catch (e) {
		return null;
	}
	if (!v || !v.add || !v.port) return null;

	let vmess_server = strip_ipv6_brackets(v.add);
	let outbound = {
		type: 'vmess',
		tag: v.ps || 'VMess',
		server: vmess_server,
		server_port: int(v.port),
		uuid: v.id,
		security: v.scy || 'auto',
		alter_id: int(v.aid || 0)
	};

	if (v.tls === 'tls') {
		outbound.tls = {
			enabled: true,
			server_name: v.sni || v.host || vmess_server,
			insecure: false
		};
	}

	let net = v.net || 'tcp';
	if (net === 'ws') {
		outbound.transport = {
			type: 'ws',
			path: v.path || '/',
			headers: {}
		};
		if (v.host) outbound.transport.headers['Host'] = v.host;
	} else if (net === 'grpc') {
		outbound.transport = {
			type: 'grpc',
			service_name: v.path || ''
		};
	}

	return outbound;
};

export function parse_trojan_link(link) {
	let clean = trim(link);
	if (!util.starts_with(clean, 'trojan://')) return null;
	let rest = substr(clean, 9);
	let tag = 'Trojan';
	let hash_pos = index(rest, '#');
	if (hash_pos >= 0) {
		tag = util.url_decode(substr(rest, hash_pos + 1));
		rest = substr(rest, 0, hash_pos);
	}
	let at_pos = index(rest, '@');
	if (at_pos < 0) return null;
	let password = util.url_decode(substr(rest, 0, at_pos));
	rest = substr(rest, at_pos + 1);

	let q_pos = index(rest, '?');
	let hostport = rest;
	let params = {};
	if (q_pos >= 0) {
		hostport = substr(rest, 0, q_pos);
		params = util.parse_query(substr(rest, q_pos + 1));
	}
	let hp = split_host_port(hostport);
	if (!hp) return null;
	let server = hp.host;
	let port = hp.port;

	let outbound = {
		type: 'trojan',
		tag: tag,
		server: server,
		server_port: port,
		password: password,
		tls: {
			enabled: true,
			server_name: params['sni'] || server,
			insecure: params['allowInsecure'] === '1'
		}
	};

	let transport_type = params['type'] || 'tcp';
	if (transport_type === 'ws') {
		outbound.transport = {
			type: 'ws',
			path: params['path'] || '/',
			headers: {}
		};
		if (params['host']) outbound.transport.headers['Host'] = params['host'];
	} else if (transport_type === 'grpc') {
		outbound.transport = {
			type: 'grpc',
			service_name: params['serviceName'] || ''
		};
	}

	return outbound;
};

export function parse_hysteria2_link(link) {
	let clean = trim(link);
	if (!util.starts_with(clean, 'hysteria2://') && !util.starts_with(clean, 'hy2://')) return null;
	let prefix_len = util.starts_with(clean, 'hysteria2://') ? 12 : 6;
	let rest = substr(clean, prefix_len);
	let tag = 'Hysteria2';
	let hash_pos = index(rest, '#');
	if (hash_pos >= 0) {
		tag = util.url_decode(substr(rest, hash_pos + 1));
		rest = substr(rest, 0, hash_pos);
	}
	let at_pos = index(rest, '@');
	if (at_pos < 0) return null;
	let password = util.url_decode(substr(rest, 0, at_pos));
	rest = substr(rest, at_pos + 1);

	let q_pos = index(rest, '?');
	let hostport = rest;
	let params = {};
	if (q_pos >= 0) {
		hostport = substr(rest, 0, q_pos);
		params = util.parse_query(substr(rest, q_pos + 1));
	}
	let hp = split_host_port(hostport);
	if (!hp) return null;
	let server = hp.host;
	let port = hp.port;

	let hy_insec = lc(params['insecure'] || params['allowInsecure'] || '');
	let outbound = {
		type: 'hysteria2',
		tag: tag,
		server: server,
		server_port: port,
		password: password,
		tls: {
			enabled: true,
			server_name: params['sni'] || server,
			insecure: (hy_insec === '1' || hy_insec === 'true')
		}
	};

	if (params['mport']) {
		let sp = normalize_hy2_server_ports(params['mport'], port);
		if (length(sp) > 0) outbound.server_ports = sp;
	}

	if (params['obfs'] && lc(params['obfs']) !== 'none') {
		outbound.obfs = {
			type: params['obfs'],
			password: params['obfs-password'] || ''
		};
	}

	sanitize_hy2_bandwidth(outbound, params);

	return outbound;
};

export function parse_tuic_link(link) {
	let clean = trim(link);
	if (!util.starts_with(clean, 'tuic://')) return null;
	let rest = substr(clean, 7);
	let tag = 'TUIC';
	let hash_pos = index(rest, '#');
	if (hash_pos >= 0) {
		tag = util.url_decode(substr(rest, hash_pos + 1));
		rest = substr(rest, 0, hash_pos);
	}
	let at_pos = index(rest, '@');
	if (at_pos < 0) return null;
	let cred = substr(rest, 0, at_pos);
	rest = substr(rest, at_pos + 1);

	let cred_parts = split(cred, ':');
	let uuid = util.url_decode(cred_parts[0]);
	let password = length(cred_parts) > 1 ? util.url_decode(cred_parts[1]) : '';

	let q_pos = index(rest, '?');
	let hostport = rest;
	let params = {};
	if (q_pos >= 0) {
		hostport = substr(rest, 0, q_pos);
		params = util.parse_query(substr(rest, q_pos + 1));
	}
	let hp = split_host_port(hostport);
	if (!hp) return null;
	let server = hp.host;
	let port = hp.port;

	let outbound = {
		type: 'tuic',
		tag: tag,
		server: server,
		server_port: port,
		uuid: uuid,
		password: password,
		congestion_control: params['congestion_control'] || 'bbr',
		tls: {
			enabled: true,
			server_name: params['sni'] || server,
			alpn: ['h3']
		}
	};

	return outbound;
};

export function parse_ss_link(link) {
	let clean = trim(link);
	if (!util.starts_with(clean, 'ss://')) return null;
	let rest = substr(clean, 5);
	let tag = 'Shadowsocks';
	let hash_pos = index(rest, '#');
	if (hash_pos >= 0) {
		tag = util.url_decode(substr(rest, hash_pos + 1));
		rest = substr(rest, 0, hash_pos);
	}

	let q_pos = index(rest, '?');
	let params = {};
	if (q_pos >= 0) {
		params = util.parse_query(substr(rest, q_pos + 1));
		rest = substr(rest, 0, q_pos);
	}

	let at_pos = index(rest, '@');
	let method = '';
	let password = '';
	let server = '';
	let port = 0;

	if (at_pos >= 0) {
		let userinfo = substr(rest, 0, at_pos);
		let hostport = substr(rest, at_pos + 1);
		let decoded = util.b64_safe_decode(userinfo);
		if (!decoded || index(decoded, ':') < 0) decoded = util.url_decode(userinfo);
		let sep = index(decoded, ':');
		if (sep > 0) {
			method = substr(decoded, 0, sep);
			password = substr(decoded, sep + 1);
		}
		let hp = split_host_port(hostport);
		if (hp) {
			server = hp.host;
			port = hp.port;
		}
	} else {
		let decoded = util.b64_safe_decode(rest);
		if (!decoded) return null;
		let at2 = index(decoded, '@');
		if (at2 < 0) return null;
		let cred = substr(decoded, 0, at2);
		let sep = index(cred, ':');
		let hp = split_host_port(substr(decoded, at2 + 1));
		if (sep > 0 && hp) {
			method = substr(cred, 0, sep);
			password = substr(cred, sep + 1);
			server = hp.host;
			port = hp.port;
		}
	}

	if (!server || !port || !method) return null;

	let outbound = {
		type: 'shadowsocks',
		tag: tag,
		server: server,
		server_port: port,
		method: method,
		password: password
	};

	if (params['plugin']) {
		let plug_raw = trim('' + params['plugin']);
		let semi = index(plug_raw, ';');
		let pname = (semi >= 0) ? trim(substr(plug_raw, 0, semi)) : plug_raw;
		let popts = (semi >= 0) ? trim(substr(plug_raw, semi + 1)) : '';
		if (pname === 'simple-obfs') pname = 'obfs-local';
		if (pname === 'obfs-local' || pname === 'v2ray-plugin') {
			outbound.plugin = pname;
			if (length(popts) > 0) outbound.plugin_opts = popts;
		}
	}

	return outbound;
};

export function parse_single_link(line) {
	let l = trim(line);
	if (util.starts_with(l, 'vless://')) return parse_vless_link(l);
	if (util.starts_with(l, 'vmess://')) return parse_vmess_link(l);
	if (util.starts_with(l, 'trojan://')) return parse_trojan_link(l);
	if (util.starts_with(l, 'hysteria2://') || util.starts_with(l, 'hy2://')) return parse_hysteria2_link(l);
	if (util.starts_with(l, 'tuic://')) return parse_tuic_link(l);
	if (util.starts_with(l, 'ss://')) return parse_ss_link(l);
	return null;
};

function yaml_strip_quotes(s) {
	let t = trim(s || '');
	let len = length(t);
	if (len >= 2) {
		let q = substr(t, 0, 1);
		if ((q === '"' || q === "'") && substr(t, len - 1, 1) === q) {
			return substr(t, 1, len - 2);
		}
	}
	return t;
}

function yaml_strip_comment(s) {
	let in_sq = false;
	let in_dq = false;
	let len = length(s);
	for (let i = 0; i < len; i++) {
		let ch = substr(s, i, 1);
		if (ch === "'" && !in_dq) in_sq = !in_sq;
		else if (ch === '"' && !in_sq) in_dq = !in_dq;
		else if (ch === '#' && !in_sq && !in_dq) {
			if (i === 0 || substr(s, i - 1, 1) === ' ' || substr(s, i - 1, 1) === '\t') {
				return trim(substr(s, 0, i));
			}
		}
	}
	return trim(s);
}

function split_flow_items(s) {
	let items = [];
	let cur = '';
	let depth = 0;
	let in_sq = false;
	let in_dq = false;
	let len = length(s);
	for (let i = 0; i < len; i++) {
		let ch = substr(s, i, 1);
		if (ch === "'" && !in_dq) in_sq = !in_sq;
		else if (ch === '"' && !in_sq) in_dq = !in_dq;
		else if (!in_sq && !in_dq) {
			if (ch === '{' || ch === '[') depth++;
			else if (ch === '}' || ch === ']') depth--;
			else if (ch === ',' && depth === 0) {
				push(items, trim(cur));
				cur = '';
				continue;
			}
		}
		cur += ch;
	}
	if (length(trim(cur)) > 0) push(items, trim(cur));
	return items;
}

function parse_yaml_scalar(raw_val) {
	let t = yaml_strip_comment(raw_val || '');
	if (length(t) === 0) return '';
	let first = substr(t, 0, 1);
	let last = substr(t, length(t) - 1, 1);
	if ((first === '"' && last === '"') || (first === "'" && last === "'")) {
		return substr(t, 1, length(t) - 2);
	}
	if (first === '{' && last === '}') {
		let inner = trim(substr(t, 1, length(t) - 2));
		let obj = {};
		let parts = split_flow_items(inner);
		for (let part in parts) {
			let cp = index(part, ':');
			if (cp > 0) {
				let k = yaml_strip_quotes(substr(part, 0, cp));
				let v = parse_yaml_scalar(substr(part, cp + 1));
				if (length(k) > 0) obj[k] = v;
			}
		}
		return obj;
	}
	if (first === '[' && last === ']') {
		let inner = trim(substr(t, 1, length(t) - 2));
		let arr = [];
		let parts = split_flow_items(inner);
		for (let part in parts) {
			if (length(part) > 0) push(arr, parse_yaml_scalar(part));
		}
		return arr;
	}
	let low = lc(t);
	if (low === 'true') return true;
	if (low === 'false') return false;
	if (low === 'null' || low === '~') return '';
	if (match(t, /^-?[0-9]+$/) && !match(t, /^0[0-9]+$/)) return int(t);
	return t;
}

function is_truthy(v) {
	return (v === true || v === 1 || lc('' + (v || '')) === 'true' || ('' + (v || '')) === '1');
}

function clash_proxy_to_outbound(p) {
	if (type(p) !== 'object') return null;
	let ptype = lc('' + (p.type || ''));
	let server = strip_ipv6_brackets(p.server || '');
	let port = int(p.port || 0);
	let tag = '' + (p.name || ptype || 'Proxy');
	if (length(server) === 0 || port <= 0) return null;

	let alpn_arr = (type(p.alpn) === 'array' && length(p.alpn) > 0) ? p.alpn : null;
	let fp = p['client-fingerprint'] || p.fingerprint || '';
	let insecure = is_truthy(p['skip-cert-verify']);
	let sni = '' + (p.servername || p.sni || '');

	let attach_transport = function(ob) {
		let net = lc('' + (p.network || 'tcp'));
		if (net === 'ws') {
			let ws = (type(p['ws-opts']) === 'object') ? p['ws-opts'] : {};
			ob.transport = {
				type: 'ws',
				path: '' + (ws.path || '/'),
				headers: {}
			};
			if (type(ws.headers) === 'object' && ws.headers.Host) {
				ob.transport.headers['Host'] = '' + ws.headers.Host;
			} else if (type(ws.headers) === 'object' && ws.headers.host) {
				ob.transport.headers['Host'] = '' + ws.headers.host;
			}
		} else if (net === 'grpc') {
			let grpc = (type(p['grpc-opts']) === 'object') ? p['grpc-opts'] : {};
			ob.transport = {
				type: 'grpc',
				service_name: '' + (grpc['grpc-service-name'] || grpc['service-name'] || '')
			};
		} else if (net === 'http' || net === 'h2') {
			let h2 = (type(p['h2-opts']) === 'object') ? p['h2-opts'] : {};
			ob.transport = {
				type: 'http',
				path: '' + (h2.path || '/')
			};
			if (type(h2.host) === 'array') ob.transport.host = h2.host;
		}
	};

	let build_tls = function(force_tls) {
		let reality = (type(p['reality-opts']) === 'object') ? p['reality-opts'] : null;
		let tls_on = force_tls || is_truthy(p.tls) || (reality !== null);
		if (!tls_on) return null;
		let t = {
			enabled: true,
			server_name: (length(sni) > 0) ? sni : server,
			insecure: insecure
		};
		if (alpn_arr) t.alpn = alpn_arr;
		if (length('' + fp) > 0) {
			t.utls = { enabled: true, fingerprint: '' + fp };
		}
		if (reality) {
			t.reality = {
				enabled: true,
				public_key: '' + (reality['public-key'] || ''),
				short_id: '' + (reality['short-id'] || '')
			};
		}
		return t;
	};

	if (ptype === 'vless') {
		let ob = {
			type: 'vless',
			tag: tag,
			server: server,
			server_port: port,
			uuid: '' + (p.uuid || '')
		};
		if (p.flow) ob.flow = '' + p.flow;
		let tls = build_tls(false);
		if (tls) ob.tls = tls;
		attach_transport(ob);
		return ob;
	}

	if (ptype === 'vmess') {
		let ob = {
			type: 'vmess',
			tag: tag,
			server: server,
			server_port: port,
			uuid: '' + (p.uuid || ''),
			security: '' + (p.cipher || 'auto'),
			alter_id: int(p.alterId || 0)
		};
		let tls = build_tls(false);
		if (tls) ob.tls = tls;
		attach_transport(ob);
		return ob;
	}

	if (ptype === 'trojan') {
		let ob = {
			type: 'trojan',
			tag: tag,
			server: server,
			server_port: port,
			password: '' + (p.password || ''),
			tls: build_tls(true)
		};
		attach_transport(ob);
		return ob;
	}

	if (ptype === 'hysteria2' || ptype === 'hy2') {
		let ob = {
			type: 'hysteria2',
			tag: tag,
			server: server,
			server_port: port,
			password: '' + (p.password || ''),
			tls: build_tls(true)
		};
		if (p.obfs && length('' + p.obfs) > 0 && lc('' + p.obfs) !== 'none') {
			ob.obfs = {
				type: '' + p.obfs,
				password: '' + (p['obfs-password'] || '')
			};
		}
		if (p.ports && length('' + p.ports) > 0) {
			let sp = normalize_hy2_server_ports(p.ports, port);
			if (length(sp) > 0) ob.server_ports = sp;
		}
		sanitize_hy2_bandwidth(ob, p);
		return ob;
	}

	if (ptype === 'tuic') {
		let tls = build_tls(true);
		if (!tls.alpn) tls.alpn = ['h3'];
		return {
			type: 'tuic',
			tag: tag,
			server: server,
			server_port: port,
			uuid: '' + (p.uuid || ''),
			password: '' + (p.password || ''),
			congestion_control: '' + (p['congestion-controller'] || p['congestion-control'] || 'bbr'),
			udp_relay_mode: '' + (p['udp-relay-mode'] || 'native'),
			tls: tls
		};
	}

	if (ptype === 'ss' || ptype === 'shadowsocks') {
		return {
			type: 'shadowsocks',
			tag: tag,
			server: server,
			server_port: port,
			method: '' + (p.cipher || p.method || 'aes-128-gcm'),
			password: '' + (p.password || '')
		};
	}

	return null;
}

export function parse_clash_yaml(text) {
	if (!text) return [];
	let clean = replace(text, '\r', '');
	let lines = split(clean, '\n');
	let in_proxies = false;
	let proxies_indent = 0;
	let item_indent = -1;
	let raw_proxies = [];
	let cur = null;
	let sub_key = '';
	let sub_indent = -1;
	let sub2_key = '';
	let sub2_indent = -1;

	let count_indent = function(s) {
		let m = match(s, /^(\s*)/);
		return (m && length(m) > 1) ? length(m[1]) : 0;
	};

	for (let raw_line in lines) {
		let clean_line = yaml_strip_comment(raw_line);
		if (length(clean_line) === 0) continue;

		let ind = count_indent(raw_line);
		if (!in_proxies) {
			if (match(clean_line, /^proxies\s*:/)) {
				in_proxies = true;
				proxies_indent = ind;
				item_indent = -1;
			}
			continue;
		}

		// Exit proxies block when another top/sibling section begins
		if (ind <= proxies_indent && substr(clean_line, 0, 1) !== '-') {
			break;
		}

		// New list item
		if (substr(clean_line, 0, 1) === '-' && (item_indent < 0 || ind <= item_indent)) {
			if (item_indent < 0) item_indent = ind;
			if (cur) push(raw_proxies, cur);
			cur = {};
			sub_key = '';
			sub_indent = -1;
			sub2_key = '';
			sub2_indent = -1;

			let after_dash = trim(substr(clean_line, 1));
			if (substr(after_dash, 0, 1) === '{') {
				let parsed_obj = parse_yaml_scalar(after_dash);
				if (type(parsed_obj) === 'object') cur = parsed_obj;
			} else {
				let cp = index(after_dash, ':');
				if (cp > 0) {
					let k = yaml_strip_quotes(substr(after_dash, 0, cp));
					let v_str = trim(substr(after_dash, cp + 1));
					if (length(v_str) > 0) {
						cur[k] = parse_yaml_scalar(v_str);
					} else {
						sub_key = k;
						sub_indent = ind;
					}
				}
			}
			continue;
		}

		if (!cur) continue;

		// Sequence element for an active nested list (e.g. alpn:\n  - h2)
		if (substr(clean_line, 0, 1) === '-' && length(sub_key) > 0) {
			if (type(cur[sub_key]) !== 'array') cur[sub_key] = [];
			push(cur[sub_key], parse_yaml_scalar(substr(clean_line, 1)));
			continue;
		}

		let cp = index(clean_line, ':');
		if (cp <= 0) continue;
		let k = yaml_strip_quotes(substr(clean_line, 0, cp));
		let v_str = trim(substr(clean_line, cp + 1));

		if (sub2_key !== '' && sub2_indent >= 0 && ind >= sub2_indent && length(sub_key) > 0 && type(cur[sub_key]) === 'object') {
			if (type(cur[sub_key][sub2_key]) !== 'object') cur[sub_key][sub2_key] = {};
			if (length(v_str) > 0) {
				cur[sub_key][sub2_key][k] = parse_yaml_scalar(v_str);
			}
		} else if (sub_key !== '' && sub_indent >= 0 && ind > sub_indent) {
			if (type(cur[sub_key]) !== 'object') cur[sub_key] = {};
			if (length(v_str) > 0) {
				cur[sub_key][k] = parse_yaml_scalar(v_str);
			} else {
				sub2_key = k;
				sub2_indent = ind;
				cur[sub_key][k] = {};
			}
		} else {
			sub2_key = '';
			sub2_indent = -1;
			if (length(v_str) > 0) {
				sub_key = '';
				sub_indent = -1;
				cur[k] = parse_yaml_scalar(v_str);
			} else {
				sub_key = k;
				sub_indent = ind;
			}
		}
	}

	if (cur) push(raw_proxies, cur);

	let outbounds = [];
	for (let pr in raw_proxies) {
		let ob = clash_proxy_to_outbound(pr);
		if (ob) push(outbounds, ob);
	}
	return outbounds;
};

export function parse_subscription_text(text) {
	let raw = trim(text);
	if (!raw) return [];

	// Try JSON sing-box subscription
	try {
		let j = json(raw);
		if (j && type(j.outbounds) === 'array') {
			let res = [];
			for (let ob in j.outbounds) {
				if (ob.type !== 'direct' && ob.type !== 'block' && ob.type !== 'dns' && ob.type !== 'selector' && ob.type !== 'urltest') {
					push(res, ob);
				}
			}
			if (length(res) > 0) return res;
		}
	} catch (e) {}

	// Try Base64 decode
	let decoded = util.b64_safe_decode(raw);
	let working = raw;
	if (decoded && (index(decoded, '://') >= 0 || index(decoded, 'proxies:') >= 0)) {
		working = decoded;
	}

	// Try Clash / Mihomo YAML proxies block
	if (match(working, /(^|\n)\s*proxies\s*:/)) {
		let yaml_nodes = parse_clash_yaml(working);
		if (length(yaml_nodes) > 0) return yaml_nodes;
	}

	let clean_work = replace(working, '\r', '');
	let lines = split(clean_work, '\n');

	let outbounds = [];
	for (let line in lines) {
		let ob = parse_single_link(line);
		if (ob) push(outbounds, ob);
	}

	return outbounds;
};

export function is_full_singbox_profile(text) {
	let raw = trim(text);
	if (!raw) return false;
	try {
		let j = json(raw);
		if (j && type(j.outbounds) === 'array' && (type(j.route) === 'object' || type(j.dns) === 'object')) {
			return true;
		}
	} catch (e) {}
	return false;
};

export function adapt_full_profile(profile, opts) {
	let p = profile;
	let options = opts || {};
	let clash_api_port = options.clash_api_port || 9090;
	let wan_dns = options.wan_dns || '1.1.1.1';

	// 0. Ensure controlled log verbosity or complete disabling to save RAM & CPU
	let is_log_disabled = (options.log_enabled === false || options.log_enabled === '0' || options.log_level === 'off');
	p.log = {
		disabled: is_log_disabled,
		level: is_log_disabled ? 'panic' : (options.log_level || 'warn'),
		timestamp: true
	};

	// 1. Ensure Clash API (only when supported by installed core) & RAM cache_file are active
	if (!p.experimental) p.experimental = {};
	let clash_api_enabled = (options.clash_api_enabled !== false && options.clash_api_enabled !== 0 && options.clash_api_enabled !== '0');
	if (clash_api_enabled) {
		let prev_secret = '';
		if (type(p.experimental.clash_api) === 'object' && p.experimental.clash_api.secret) {
			prev_secret = '' + p.experimental.clash_api.secret;
		}
		p.experimental.clash_api = {
			external_controller: '127.0.0.1:' + clash_api_port,
			secret: prev_secret
		};
	} else {
		delete p.experimental.clash_api;
	}
	if (!p.experimental.cache_file) {
		p.experimental.cache_file = {
			enabled: true,
			path: '/tmp/singbox_cache.db',
			store_rdrc: false
		};
	} else {
		p.experimental.cache_file.enabled = true;
		p.experimental.cache_file.path = '/tmp/singbox_cache.db';
		p.experimental.cache_file.store_rdrc = false;
	}
	let mem_prof = resolve_memory_profile(options.mem_total_mb);
	if (!p.experimental.debug || type(p.experimental.debug) !== 'object') {
		p.experimental.debug = {};
	}
	delete p.experimental.debug.oom_killer;
	p.experimental.debug.gc_percent = mem_prof.gc_percent;
	p.experimental.debug.memory_limit = mem_prof.memory_limit;

	// 2. Adapt Inbounds for Router Transparent Proxy
	let is_tun_mode = (options.mode === 'tun');
	let ipv6_proxy = (options.ipv6_proxy === true || options.ipv6_proxy === 1 || options.ipv6_proxy === '1');
	let proxy_has_ipv6 = (options.proxy_has_ipv6 !== false);
	let allow_proxy_v6 = (ipv6_proxy && proxy_has_ipv6);
	let dns_hijack = (options.dns_hijack !== false && options.dns_hijack !== 0 && options.dns_hijack !== '0');
	let default_tun_stack = (mem_prof.mem_mb <= 0 || mem_prof.mem_mb <= 128) ? 'system' : 'mixed';
	let pref_tun_stack = (options.tun_stack === 'system' || options.tun_stack === 'mixed' || options.tun_stack === 'gvisor') ? options.tun_stack : '';
	let has_tun = false;
	let has_dns_in = false;
	let has_tproxy = false;
	let has_mixed = false;
	let adapted_inbounds = [];
	if (p.inbounds && type(p.inbounds) === 'array') {
		for (let ib in p.inbounds) {
			if (!ib) continue;
			if (ib.type === 'tun') {
				if (!is_tun_mode) continue;
				has_tun = true;
				ib.interface_name = 'tun0';
				ib.address = ipv6_proxy ? ['172.19.0.1/30', 'fdfe:dcba:9876::1/126'] : ['172.19.0.1/30'];
				ib.strict_route = false;
				if (length(pref_tun_stack) > 0) {
					ib.stack = pref_tun_stack;
				} else if (mem_prof.mem_mb <= 0 || mem_prof.mem_mb <= 128) {
					ib.stack = 'system';
				} else {
					ib.stack = (ib.stack === 'mixed' || ib.stack === 'gvisor' || ib.stack === 'system') ? ib.stack : default_tun_stack;
				}
				ib.mtu = (type(ib.mtu) === 'int' && ib.mtu >= 1280) ? ib.mtu : 9000;
				ib.endpoint_independent_nat = true;
				ib.auto_route = true;
				push(adapted_inbounds, ib);
			} else if (ib.tag === 'dns-in') {
				has_dns_in = true;
				ib.listen = '::';
				ib.listen_port = 6450;
				push(adapted_inbounds, ib);
			} else if (ib.type === 'tproxy' || ib.tag === 'tproxy-in') {
				if (is_tun_mode) continue;
				has_tproxy = true;
				ib.listen = '::';
				if (options.tproxy_port && int(options.tproxy_port) > 0) ib.listen_port = int(options.tproxy_port);
				if (!ib.udp_timeout) ib.udp_timeout = '3m';
				push(adapted_inbounds, ib);
			} else if (ib.type === 'mixed' || ib.tag === 'mixed-in') {
				has_mixed = true;
				push(adapted_inbounds, build_mixed_inbound(options));
			} else {
				push(adapted_inbounds, ib);
			}
		}
	}
	p.inbounds = adapted_inbounds;

	if (is_tun_mode && !has_tun) {
		unshift(p.inbounds, {
			type: 'tun',
			tag: 'tun-in',
			interface_name: 'tun0',
			address: ipv6_proxy ? ['172.19.0.1/30', 'fdfe:dcba:9876::1/126'] : ['172.19.0.1/30'],
			mtu: 9000,
			auto_route: true,
			strict_route: false,
			stack: length(pref_tun_stack) > 0 ? pref_tun_stack : default_tun_stack,
			endpoint_independent_nat: true
		});
	}

	if (!is_tun_mode && !has_tproxy) {
		push(p.inbounds, {
			type: 'tproxy',
			tag: 'tproxy-in',
			listen: '::',
			listen_port: 1536,
			udp_timeout: '3m'
		});
	}

	if (!has_mixed) {
		push(p.inbounds, build_mixed_inbound(options));
	}

	if (!has_dns_in) {
		push(p.inbounds, {
			type: 'direct',
			tag: 'dns-in',
			listen: '::',
			listen_port: 6450
		});
	}

	// 3. Adapt Route Rules (migrate deprecated block/dns outbounds + enforce 1.14+ rule order)
	let block_tags = { 'block': true };
	let dns_out_tags = { 'dns-out': true };
	if (p.outbounds && type(p.outbounds) === 'array') {
		let kept_outbounds = [];
		for (let ob in p.outbounds) {
			if (!ob) continue;
			if (ob.type === 'block') {
				if (ob.tag) block_tags[ob.tag] = true;
				continue;
			}
			if (ob.type === 'dns') {
				if (ob.tag) dns_out_tags[ob.tag] = true;
				continue;
			}
			push(kept_outbounds, ob);
		}
		p.outbounds = kept_outbounds;
	}
	if (p.route && p.route.final && (block_tags[p.route.final] || dns_out_tags[p.route.final])) {
		delete p.route.final;
	}

	let block_ads = (options.block_ads !== false && options.block_ads !== 0 && options.block_ads !== '0');
	let skip_heavy_ads = (!mem_prof.allow_heavy_ads && options.force_ads !== true);
	let bypass_iran = (options.bypass_iran !== false && options.bypass_iran !== 0 && options.bypass_iran !== '0');
	let ntp_domains = collect_ntp_domains(options.ntp_servers);
	let heavy_ad_tags = {
		'ads-merged-domains': true,
		'geosite-ads': true,
		'geosite-category-ads-all': true
	};
	let ad_tag_set = {
		'ads-merged-domains': true,
		'ads-merged-ips': true,
		'geosite-ads': true,
		'geosite-category-ads-all': true,
		'geoip-ad': true
	};
	let ir_tag_set = {
		'iran-all-domains': true,
		'iran-all-ips': true,
		'geosite-ir': true,
		'geoip-ir': true
	};
	let matches_rule_set_map = function(rule_obj, tag_map) {
		if (!rule_obj || !rule_obj.rule_set) return false;
		let arr = type(rule_obj.rule_set) === 'array' ? rule_obj.rule_set : [rule_obj.rule_set];
		for (let t in arr) {
			if (t && tag_map[t]) return true;
		}
		return false;
	};

	if (p.route && type(p.route.rules) === 'array') {
		let has_quic_reject = false;
		let has_apple_reject = false;
		let filtered_rules = [];
		for (let r in p.route.rules) {
			if (!r) continue;
			if (r.outbound && block_tags[r.outbound]) {
				delete r.outbound;
				r.action = 'reject';
			} else if (r.outbound && dns_out_tags[r.outbound]) {
				delete r.outbound;
				r.action = 'hijack-dns';
			}
			// Strip standalone preamble rules so we can re-emit them in guaranteed 1.14+ order
			if (r.action === 'sniff' && !r.inbound && !r.outbound && !r.domain && !r.domain_suffix && !r.rule_set && !r.port && !r.protocol) {
				continue;
			}
			if (r.action === 'hijack-dns' && r.protocol === 'dns' && !r.inbound && !r.domain && !r.rule_set) {
				continue;
			}
			if (r.action === 'hijack-dns' && r.inbound && type(r.inbound) === 'array' && length(r.inbound) === 1 && r.inbound[0] === 'dns-in') {
				continue;
			}
			if (r.ip_version === 6 && r.action === 'reject' && !r.inbound && !r.outbound && !r.domain && !r.domain_suffix && !r.rule_set && !r.port && !r.protocol) {
				continue;
			}
			if (r.action === 'reject' && r.port === 443 && r.network === 'udp' && !r.inbound && !r.domain && !r.domain_suffix && !r.rule_set && !r.ip_cidr) {
				has_quic_reject = true;
				continue;
			}
			if (!block_ads && matches_rule_set_map(r, ad_tag_set)) {
				continue;
			}
			if (skip_heavy_ads && matches_rule_set_map(r, heavy_ad_tags)) {
				continue;
			}
			if (!bypass_iran && matches_rule_set_map(r, ir_tag_set)) {
				continue;
			}
			push(filtered_rules, r);
			if (r.action === 'reject' && r.domain_suffix && type(r.domain_suffix) === 'array') {
				for (let ds in r.domain_suffix) {
					if (ds === 'mask.icloud.com') has_apple_reject = true;
				}
			}
		}

		let dns_hijack = (options.dns_hijack !== false && options.dns_hijack !== 0 && options.dns_hijack !== '0');
		let block_quic = (options.block_quic !== false && options.block_quic !== 0 && options.block_quic !== '0');
		let ordered_rules = [
			{ inbound: ['dns-in'], action: 'hijack-dns' },
			{ port: 123, network: 'udp', outbound: 'direct' },
			{ action: 'sniff' }
		];
		if (dns_hijack) {
			push(ordered_rules, { protocol: 'dns', action: 'hijack-dns' });
			push(ordered_rules, { port: 853, action: 'reject' });
		}
		if (!ipv6_proxy) {
			push(ordered_rules, {
				ip_version: 6,
				action: 'reject'
			});
		}
		if (length(ntp_domains) > 0) {
			push(ordered_rules, {
				domain_suffix: ntp_domains,
				outbound: 'direct'
			});
		}
		if (block_quic || has_quic_reject) {
			if (options.block_quic !== false && options.block_quic !== 0 && options.block_quic !== '0') {
				push(ordered_rules, {
					port: 443,
					network: 'udp',
					action: 'reject'
				});
			}
		}
		for (let r in filtered_rules) {
			if (r && r.port === 853 && r.action === 'reject') continue;
			push(ordered_rules, r);
		}
		p.route.rules = ordered_rules;

		// Prevent double-proxy stalls on iOS by disabling Apple Private Relay
		if (!has_apple_reject) {
			push(p.route.rules, {
				domain_suffix: [
					'mask.icloud.com',
					'mask-h2.icloud.com',
					'apple-relay.fastly-edge.com',
					'apple-relay.cloudflare.com'
				],
				action: 'reject'
			});
		}
		if (ipv6_proxy && !allow_proxy_v6) {
			push(p.route.rules, {
				ip_version: 6,
				action: 'reject'
			});
		}
	}

	// 3b. Prefer pre-bundled local .srs rule-sets when present on router (/tmp/singbox_rules first)
	if (p.route && type(p.route.rule_set) === 'array') {
		let local_file_map = {
			'iran-all-domains': 'iran-all-domains.srs',
			'iran-all-ips': 'iran-all-ips.srs',
			'ads-merged-domains': 'ads-merged-domains.srs',
			'ads-merged-ips': 'ads-merged-ips.srs',
			'geosite-ir': 'iran-all-domains.srs',
			'geoip-ir': 'iran-all-ips.srs',
			'geosite-ads': 'ads-merged-domains.srs',
			'geosite-category-ads-all': 'ads-merged-domains.srs'
		};
		let next_rule_sets = [];
		for (let rs in p.route.rule_set) {
			if (!rs || !rs.tag) continue;
			if (skip_heavy_ads && heavy_ad_tags[rs.tag]) continue;
			if (!block_ads && ad_tag_set[rs.tag]) continue;
			if (!bypass_iran && ir_tag_set[rs.tag]) continue;
			if (rs.type === 'remote' || rs.type === 'local') {
				let fname = local_file_map[rs.tag] || (rs.tag + '.srs');
				let lp = resolve_srs_path(fname);
				if (lp) {
					delete rs.url;
					delete rs.download_detour;
					delete rs.update_interval;
					rs.type = 'local';
					rs.format = 'binary';
					rs.path = lp;
				}
			}
			push(next_rule_sets, rs);
		}
		p.route.rule_set = next_rule_sets;
	}

	// 3c. Enforce explicit fwmark (0x2024 = 8228) on all sing-box outbounds to guarantee zero TPROXY loop risk
	if (!p.route) p.route = {};
	p.route.default_mark = 8228;

	// 4. Adapt DNS Strategy, Optional FakeIP->Real-IP Bypass, FakeIPv6 & Direct/AAAA Rules
	let disable_fakeip = (options.disable_fakeip !== false && options.disable_fakeip !== 0 && options.disable_fakeip !== '0');
	if (p.dns) {
		if (disable_fakeip && type(p.dns.servers) === 'array') {
			let fake_tags = {};
			for (let s in p.dns.servers) {
				if (s && s.type === 'fakeip' && s.tag) {
					fake_tags[s.tag] = true;
				}
			}
			if (length(keys(fake_tags)) > 0) {
				let remote_tag = '';
				if (p.dns.final && !fake_tags[p.dns.final] && p.dns.final !== 'direct-dns' && p.dns.final !== 'local') {
					remote_tag = p.dns.final;
				}
				if (length(remote_tag) === 0) {
					for (let s in p.dns.servers) {
						if (s && s.tag && !fake_tags[s.tag] && s.tag !== 'direct-dns' && s.tag !== 'block' && s.type !== 'local') {
							remote_tag = s.tag;
							break;
						}
					}
				}
				if (length(remote_tag) > 0) {
					let kept_servers = [];
					for (let s in p.dns.servers) {
						if (s && s.type !== 'fakeip') {
							push(kept_servers, s);
						}
					}
					p.dns.servers = kept_servers;
					if (!p.dns.final || fake_tags[p.dns.final]) {
						p.dns.final = remote_tag;
					}
					if (type(p.dns.rules) === 'array') {
						let real_rules = [];
						for (let dr in p.dns.rules) {
							if (!dr) continue;
							if (dr.server && fake_tags[dr.server]) {
								dr.server = remote_tag;
							}
							push(real_rules, dr);
						}
						p.dns.rules = real_rules;
					}
				}
			}
		}
		if (type(p.dns.rules) === 'array') {
			let filtered_dns = [];
			for (let dr in p.dns.rules) {
				if (!dr) continue;
				if (matches_rule_set_map(dr, ad_tag_set)) {
					if (!block_ads) continue;
					if (skip_heavy_ads && matches_rule_set_map(dr, heavy_ad_tags)) continue;
					if (dr.action === 'reject') {
						dr = { rule_set: dr.rule_set, action: 'predefined', rcode: 'NXDOMAIN' };
					}
				}
				if (!bypass_iran && matches_rule_set_map(dr, ir_tag_set)) {
					continue;
				}
				push(filtered_dns, dr);
			}
			p.dns.rules = filtered_dns;
		}
		if (ipv6_proxy) {
			if (!p.dns.strategy || p.dns.strategy === 'ipv4_only') {
				p.dns.strategy = 'prefer_ipv4';
			}
			if (type(p.dns.servers) === 'array') {
				for (let s in p.dns.servers) {
					if (s && s.type === 'fakeip') {
						if (allow_proxy_v6 && !s.inet6_range) {
							s.inet6_range = 'fc00::/18';
						} else if (!allow_proxy_v6) {
							delete s.inet6_range;
						}
					}
				}
			}
			if (type(p.dns.rules) === 'array') {
				let next_dns_rules = [];
				let inserted_v4_guard = false;
				for (let dr in p.dns.rules) {
					if (!dr) continue;
					// Strip blanket AAAA drops so international/FakeIP domains can resolve AAAA through proxy when supported
					if (dr.action === 'predefined' && type(dr.query_type) === 'array' && index(dr.query_type, 'AAAA') >= 0 && !dr.domain && !dr.domain_suffix && !dr.domain_keyword && !dr.domain_regex && !dr.rule_set && !dr.clash_mode) {
						continue;
					}
					if ((!dr.action || dr.action === 'route') && dr.server === 'fakeip' && type(dr.query_type) === 'array') {
						if (allow_proxy_v6 && index(dr.query_type, 'A') >= 0 && index(dr.query_type, 'AAAA') < 0) {
							push(dr.query_type, 'AAAA');
						} else if (!allow_proxy_v6 && index(dr.query_type, 'AAAA') >= 0) {
							let only_a = [];
							for (let qt in dr.query_type) {
								if (qt !== 'AAAA') push(only_a, qt);
							}
							dr.query_type = only_a;
						}
					}
					if (!allow_proxy_v6 && !inserted_v4_guard && (!dr.action || dr.action === 'route') && dr.server && dr.server !== 'direct-dns' && dr.server !== 'local' && dr.server !== 'ntp-dns' && dr.server !== 'block') {
						push(next_dns_rules, {
							query_type: ['AAAA'],
							action: 'predefined',
							rcode: 'NOERROR'
						});
						inserted_v4_guard = true;
					}
					// Keep domestic direct DNS IPv4-only when ISP WAN lacks global IPv6 route
					if (options.has_ipv6 === false && (!dr.action || dr.action === 'route') && dr.server === 'direct-dns' && (dr.rule_set || dr.domain_suffix || dr.domain || dr.domain_keyword || dr.domain_regex || dr.clash_mode)) {
						let pre_v4 = { query_type: ['AAAA'], action: 'predefined', rcode: 'NOERROR' };
						if (dr.clash_mode) pre_v4.clash_mode = dr.clash_mode;
						if (dr.rule_set) pre_v4.rule_set = dr.rule_set;
						if (dr.domain_suffix) pre_v4.domain_suffix = dr.domain_suffix;
						if (dr.domain) pre_v4.domain = dr.domain;
						if (dr.domain_keyword) pre_v4.domain_keyword = dr.domain_keyword;
						if (dr.domain_regex) pre_v4.domain_regex = dr.domain_regex;
						push(next_dns_rules, pre_v4);
					}
					push(next_dns_rules, dr);
				}
				if (!allow_proxy_v6 && !inserted_v4_guard) {
					push(next_dns_rules, {
						query_type: ['AAAA'],
						action: 'predefined',
						rcode: 'NOERROR'
					});
				}
				p.dns.rules = next_dns_rules;
			}
		} else {
			p.dns.strategy = 'ipv4_only';
			if (type(p.dns.rules) !== 'array') p.dns.rules = [];
			unshift(p.dns.rules, {
				query_type: ['AAAA'],
				action: 'predefined',
				rcode: 'NOERROR'
			});
		}
		if (dns_hijack) {
			if (type(p.dns.rules) !== 'array') p.dns.rules = [];
			unshift(p.dns.rules, {
				domain: ['use-application-dns.net'],
				action: 'predefined',
				rcode: 'NXDOMAIN'
			});
		}
		if (length(ntp_domains) > 0) {
			if (type(p.dns.rules) !== 'array') p.dns.rules = [];
			unshift(p.dns.rules, {
				domain_suffix: ntp_domains,
				server: 'ntp-dns'
			});
		}
		if (!p.dns.cache_capacity || int(p.dns.cache_capacity) <= 0 || int(p.dns.cache_capacity) > mem_prof.dns_cache_capacity) {
			p.dns.cache_capacity = mem_prof.dns_cache_capacity;
		}
		if (type(options.device_rules) === 'array' && length(options.device_rules) > 0) {
			let d_tag = 'direct-dns';
			let r_tag = 'remote-dns';
			let f_tag = '';
			if (type(p.dns.servers) === 'array') {
				for (let s in p.dns.servers) {
					if (!s || !s.tag) continue;
					if (s.type === 'fakeip') f_tag = s.tag;
					else if (!s.detour && s.tag !== 'ntp-dns' && s.tag !== 'block') d_tag = s.tag;
					else if (s.detour) r_tag = s.tag;
				}
			}
			p.dns.rules = inject_device_dns_rules(p.dns.rules, options.device_rules, {
				direct_tag: d_tag,
				remote_tag: r_tag,
				fakeip_tag: f_tag,
				has_ipv6: (options.has_ipv6 === true),
				ipv6_proxy: ipv6_proxy,
				allow_proxy_v6: allow_proxy_v6
			});
		}
	}

	// 4. Adapt Direct DNS to prevent local resolver loops on router & ensure plain UDP ntp-dns
	if (p.dns && type(p.dns.servers) === 'array') {
		let has_ntp_dns = false;
		for (let s in p.dns.servers) {
			if (s.tag === 'ntp-dns') has_ntp_dns = true;
			if (s.type === 'local') {
				s.type = 'udp';
				s.server = wan_dns;
				s.server_port = 53;
				delete s.detour;
			} else if (s.tag === 'direct-dns') {
				delete s.detour;
			}
		}
		if (!has_ntp_dns) {
			push(p.dns.servers, {
				tag: 'ntp-dns',
				type: 'udp',
				server: wan_dns,
				server_port: 53
			});
		}
	}

	// 5. Sanitize selector/urltest outbound dependencies so missing/typoed remote tags cannot crash sing-box
	let first_urltest_tag = null;
	if (p.outbounds && type(p.outbounds) === 'array') {
		let valid_tags = {};
		let leaf_tags = [];
		let ipv6_tags = {};
		for (let ob in p.outbounds) {
			if (ob && ob.tag) {
				valid_tags[ob.tag] = true;
				if (ob.type === 'urltest' && !first_urltest_tag) {
					first_urltest_tag = ob.tag;
				}
				if (ob.type !== 'selector' && ob.type !== 'urltest' && ob.type !== 'direct' && ob.type !== 'block' && ob.type !== 'dns') {
					push(leaf_tags, ob.tag);
					// TCP TLS fragmentation hurts UDP/QUIC handshake & upload throughput; keep only on TCP outbounds
					if (ob.type === 'hysteria2' || ob.type === 'tuic') {
						if (ob.tls) {
							delete ob.tls.fragment;
							delete ob.tls.record_fragment;
							delete ob.tls.fragment_fallback_delay;
						}
						if (ob.type === 'hysteria2') {
							sanitize_hy2_bandwidth(ob);
							let sp = normalize_hy2_server_ports(ob.server_ports, ob.server_port);
							let is_multi = false;
							if (length(sp) > 1) is_multi = true;
							else if (length(sp) === 1) {
								let mp = split(sp[0], ':');
								if (length(mp) === 2 && mp[0] !== mp[1]) is_multi = true;
							}
							if (is_multi) {
								ob.server_ports = sp;
								delete ob.server_port;
								if (!ob.hop_interval) ob.hop_interval = '45s';
							} else {
								delete ob.server_ports;
								delete ob.hop_interval;
							}
						}
					}
					if (ob.server && index(ob.server, ':') >= 0) {
						ipv6_tags[ob.tag] = true;
					}
				}
			}
		}
		if (p.endpoints && type(p.endpoints) === 'array') {
			for (let ep in p.endpoints) {
				if (ep && ep.tag) {
					valid_tags[ep.tag] = true;
					push(leaf_tags, ep.tag);
				}
			}
		}

		for (let ob in p.outbounds) {
			if (ob && (ob.type === 'selector' || ob.type === 'urltest') && type(ob.outbounds) === 'array') {
				let cleaned = [];
				let seen = {};
				for (let dep in ob.outbounds) {
					if (dep && dep !== ob.tag && valid_tags[dep] && !seen[dep]) {
						if (ob.type === 'urltest' && options.has_ipv6 === false && ipv6_tags[dep]) {
							continue;
						}
						seen[dep] = true;
						push(cleaned, dep);
					}
				}
				if (length(cleaned) === 0) {
					for (let lt in leaf_tags) {
						if (!seen[lt]) {
							if (ob.type === 'urltest' && options.has_ipv6 === false && ipv6_tags[lt]) {
								continue;
							}
							seen[lt] = true;
							push(cleaned, lt);
						}
					}
					if (length(cleaned) === 0 && length(leaf_tags) > 0) {
						push(cleaned, leaf_tags[0]);
					}
					if (length(cleaned) === 0 && valid_tags['direct']) {
						push(cleaned, 'direct');
					}
				}
				ob.outbounds = cleaned;
				if (ob.type === 'selector' && ob.tag === 'proxy') {
					if (valid_tags['direct'] && !seen['direct']) {
						push(ob.outbounds, 'direct');
					}
					// Immediately tear down old connections when user switches node manually
					ob.interrupt_exist_connections = true;
				}
				if (ob.type === 'urltest') {
					// Enforce HTTPS probe so TLS-dead servers failing HTTPS cannot win HTTP-only probes
					ob.url = 'https://cp.cloudflare.com/generate_204';
					if (!ob.interval || ob.interval === '1m' || ob.interval === '2m' || ob.interval === '3m') {
						ob.interval = '5m';
					}
					if (!ob.tolerance || ob.tolerance > 50) {
						ob.tolerance = 40;
					}
				}
				if (ob.type === 'selector' && ob.default && !valid_tags[ob.default]) {
					ob.default = length(cleaned) > 0 ? cleaned[0] : null;
				}
			}
		}
	}

	// 6. If default_node is selected by user, set it on the main selector outbound
	let active_sel_tag = 'proxy';
	if (options.default_node && p.outbounds && type(p.outbounds) === 'array') {
		let target_sel = 'proxy';
		let has_proxy_sel = false;
		for (let ob0 in p.outbounds) {
			if (ob0 && ob0.type === 'selector' && ob0.tag === 'proxy') {
				has_proxy_sel = true;
				break;
			}
		}
		if (!has_proxy_sel) {
			for (let ob0 in p.outbounds) {
				if (ob0 && ob0.type === 'selector' && ob0.tag) {
					target_sel = ob0.tag;
					break;
				}
			}
		}
		active_sel_tag = target_sel;
		for (let ob in p.outbounds) {
			if (ob.type === 'selector' && ob.tag === target_sel) {
				let matched = null;
				if (type(ob.outbounds) === 'array') {
					if (options.default_node === 'auto' && first_urltest_tag) {
						matched = first_urltest_tag;
					}
					if (!matched) {
						for (let candidate in ob.outbounds) {
							if (candidate === options.default_node) {
								matched = candidate;
								break;
							}
						}
					}
					if (!matched) {
						for (let candidate in ob.outbounds) {
							if (index(candidate, 'Auto') >= 0 || index(candidate, 'auto') >= 0) {
								matched = candidate;
								break;
							}
						}
						if (!matched && length(ob.outbounds) > 0) {
							matched = ob.outbounds[0];
						}
					}
				}
				if (matched) {
					ob.default = matched;
				}
			}
		}
	}

	if (p.route && type(p.route.rules) === 'array' && type(options.device_rules) === 'array' && length(options.device_rules) > 0) {
		let full_valid_tags = {};
		if (type(p.outbounds) === 'array') {
			for (let ob in p.outbounds) {
				if (ob && ob.tag) full_valid_tags[ob.tag] = true;
			}
		}
		if (type(p.endpoints) === 'array') {
			for (let ep in p.endpoints) {
				if (ep && ep.tag) full_valid_tags[ep.tag] = true;
			}
		}
		p.route.rules = inject_device_route_rules(p.route.rules, options.device_rules, full_valid_tags, active_sel_tag);
	}

	return p;
};
