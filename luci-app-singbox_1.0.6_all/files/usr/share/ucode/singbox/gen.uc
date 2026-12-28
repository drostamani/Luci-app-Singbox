import * as util from 'singbox.util';
import * as parser from 'singbox.parser';

export function generate_config(opts) {
	let options = opts || {};
	let tproxy_port = options.tproxy_port || 1536;
	let mixed_port = options.mixed_port || 2080;
	let clash_api_port = options.clash_api_port || 9090;
	let bypass_iran = options.bypass_iran !== false;
	let block_ads = options.block_ads !== false;
	let nodes = options.nodes || [];
	let default_node = options.default_node || 'auto';
	let ipv6_proxy = (options.ipv6_proxy === true || options.ipv6_proxy === 1 || options.ipv6_proxy === '1');
	let proxy_has_ipv6 = (options.proxy_has_ipv6 !== false);
	let allow_proxy_v6 = (ipv6_proxy && proxy_has_ipv6);
	let mem_prof = parser.resolve_memory_profile(options.mem_total_mb);
	let skip_heavy_ads = (!mem_prof.allow_heavy_ads && options.force_ads !== true);
	let default_tun_stack = (mem_prof.mem_mb <= 0 || mem_prof.mem_mb <= 128) ? 'system' : 'mixed';
	let tun_stack = (options.tun_stack === 'system' || options.tun_stack === 'mixed' || options.tun_stack === 'gvisor') ? options.tun_stack : default_tun_stack;
	let ntp_domains = parser.collect_ntp_domains(options.ntp_servers);
	let dns_hijack = (options.dns_hijack !== false && options.dns_hijack !== 0 && options.dns_hijack !== '0');
	let disable_fakeip = (options.disable_fakeip !== false && options.disable_fakeip !== 0 && options.disable_fakeip !== '0');
	let block_quic = (options.block_quic !== false && options.block_quic !== 0 && options.block_quic !== '0');

	let mixed_ib = parser.build_mixed_inbound(options);

	let inbounds = [
		{
			type: 'tproxy',
			tag: 'tproxy-in',
			listen: '::',
			listen_port: tproxy_port,
			udp_timeout: '3m'
		},
		mixed_ib,
		{
			type: 'direct',
			tag: 'dns-in',
			listen: '::',
			listen_port: 6450
		}
	];

	if (options.mode === 'tun') {
		let tun_ib = {
			type: 'tun',
			tag: 'tun-in',
			interface_name: 'tun0',
			address: ipv6_proxy ? [
				'172.19.0.1/30',
				'fdfe:dcba:9876::1/126'
			] : [
				'172.19.0.1/30'
			],
			mtu: 9000,
			auto_route: true,
			strict_route: false,
			stack: tun_stack,
			endpoint_independent_nat: true
		};
		inbounds = [
			tun_ib,
			mixed_ib,
			{
				type: 'direct',
				tag: 'dns-in',
				listen: '::',
				listen_port: 6450
			}
		];
	}

	let outbounds = [];

	// Collect proxy node tags
	let node_tags = [];
	for (let n in nodes) {
		if (n && n.tag) {
			push(node_tags, n.tag);
		}
	}

	// 1. selector outbound: proxy
	let selector_outbounds = [];
	if (length(node_tags) > 0) {
		push(selector_outbounds, 'auto');
		for (let tag in node_tags) {
			push(selector_outbounds, tag);
		}
	}
	push(selector_outbounds, 'direct');

	let selected_default = 'direct';
	if (length(node_tags) > 0) {
		selected_default = 'auto';
		for (let s in selector_outbounds) {
			if (s === default_node) {
				selected_default = default_node;
				break;
			}
		}
	}

	push(outbounds, {
		type: 'selector',
		tag: 'proxy',
		outbounds: selector_outbounds,
		default: selected_default,
		interrupt_exist_connections: true
	});

	// 2. urltest outbound: auto (only if proxy nodes exist)
	if (length(node_tags) > 0) {
		let urltest_outbounds = [];
		for (let n in nodes) {
			if (n && n.tag) {
				if (options.has_ipv6 === false && n.server && index(n.server, ':') >= 0) {
					continue;
				}
				push(urltest_outbounds, n.tag);
			}
		}
		if (length(urltest_outbounds) === 0) {
			for (let tag in node_tags) {
				push(urltest_outbounds, tag);
			}
		}
		push(outbounds, {
			type: 'urltest',
			tag: 'auto',
			outbounds: urltest_outbounds,
			url: 'https://cp.cloudflare.com/generate_204',
			interval: '5m',
			tolerance: 40
		});
	}

	// 3. User proxy nodes (deep-clone so callers/nodes.json are never mutated)
	for (let n in nodes) {
		if (n && n.tag) {
			let ob = json(sprintf('%J', n));
			if (ob.type === 'hysteria2' || ob.type === 'tuic') {
				if (ob.tls) {
					delete ob.tls.fragment;
					delete ob.tls.record_fragment;
					delete ob.tls.fragment_fallback_delay;
				}
				if (ob.type === 'hysteria2') {
					parser.sanitize_hy2_bandwidth(ob);
					let sp = parser.normalize_hy2_server_ports(ob.server_ports, ob.server_port);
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
			push(outbounds, ob);
		}
	}

	// 4. Default standard outbounds
	push(outbounds, {
		type: 'direct',
		tag: 'direct'
	});

	// Rule sets
	let rule_sets = [];
	let has_ads_dom = false;
	let has_ads_ip = false;
	let has_iran_dom = false;
	let has_iran_ip = false;

	if (block_ads) {
		if (!skip_heavy_ads) {
			let ads_dom_path = parser.resolve_srs_path('ads-merged-domains.srs');
			if (ads_dom_path) {
				push(rule_sets, {
					type: 'local',
					tag: 'ads-merged-domains',
					format: 'binary',
					path: ads_dom_path
				});
				has_ads_dom = true;
			}
		}
		let ads_ip_path = parser.resolve_srs_path('ads-merged-ips.srs');
		if (ads_ip_path) {
			push(rule_sets, {
				type: 'local',
				tag: 'ads-merged-ips',
				format: 'binary',
				path: ads_ip_path
			});
			has_ads_ip = true;
		}
	}

	if (bypass_iran) {
		let ir_dom_path = parser.resolve_srs_path('iran-all-domains.srs');
		if (ir_dom_path) {
			push(rule_sets, {
				type: 'local',
				tag: 'iran-all-domains',
				format: 'binary',
				path: ir_dom_path
			});
			has_iran_dom = true;
		}
		let ir_ip_path = parser.resolve_srs_path('iran-all-ips.srs');
		if (ir_ip_path) {
			push(rule_sets, {
				type: 'local',
				tag: 'iran-all-ips',
				format: 'binary',
				path: ir_ip_path
			});
			has_iran_ip = true;
		}
	}

	// Route rules (deterministic 1.14+ order: dns-in hijack -> NTP -> sniff -> dns protocol hijack -> ipv6 reject -> private -> QUIC reject -> rule_sets)
	let rules = [
		{
			inbound: ['dns-in'],
			action: 'hijack-dns'
		},
		{
			port: 123,
			network: 'udp',
			outbound: 'direct'
		},
		{
			action: 'sniff'
		}
	];
	if (dns_hijack) {
		push(rules, {
			protocol: 'dns',
			action: 'hijack-dns'
		});
		push(rules, {
			port: 853,
			action: 'reject'
		});
	}

	push(rules, {
		ip_is_private: true,
		outbound: 'direct'
	});
	push(rules, {
		ip_cidr: [
			'224.0.0.0/4',
			'240.0.0.0/4'
		],
		outbound: 'direct'
	});

	if (!ipv6_proxy && options.dns_strategy !== 'prefer_ipv6') {
		push(rules, {
			ip_version: 6,
			action: 'reject'
		});
	}

	if (length(ntp_domains) > 0) {
		push(rules, {
			domain_suffix: ntp_domains,
			outbound: 'direct'
		});
	}

	if (block_quic) {
		push(rules, {
			port: 443,
			network: 'udp',
			action: 'reject'
		});
	}

	if (block_ads) {
		let ad_sets = [];
		if (has_ads_dom) push(ad_sets, 'ads-merged-domains');
		if (has_ads_ip) push(ad_sets, 'ads-merged-ips');
		if (length(ad_sets) > 0) {
			push(rules, {
				rule_set: ad_sets,
				action: 'reject'
			});
		}
	}

	if (options.custom_direct_domains && length(options.custom_direct_domains) > 0) {
		let d_doms = split(trim(options.custom_direct_domains), /[,\s]+/);
		if (length(d_doms) > 0) {
			push(rules, {
				domain_suffix: d_doms,
				outbound: 'direct'
			});
		}
	}

	if (options.custom_proxy_domains && length(options.custom_proxy_domains) > 0) {
		let p_doms = split(trim(options.custom_proxy_domains), /[,\s]+/);
		if (length(p_doms) > 0) {
			push(rules, {
				domain_suffix: p_doms,
				outbound: 'proxy'
			});
		}
	}

	if (bypass_iran) {
		let ir_sets = [];
		if (has_iran_dom) push(ir_sets, 'iran-all-domains');
		if (has_iran_ip) push(ir_sets, 'iran-all-ips');
		if (length(ir_sets) > 0) {
			push(rules, {
				rule_set: ir_sets,
				outbound: 'direct'
			});
		}
	}

	let dns_rules = [];

	if (!ipv6_proxy) {
		push(dns_rules, {
			query_type: ['AAAA'],
			action: 'predefined',
			rcode: 'NOERROR'
		});
	}

	// 0. Direct plain-UDP DNS for NTP to prevent RTC boot deadlocks
	if (length(ntp_domains) > 0) {
		push(dns_rules, {
			domain_suffix: ntp_domains,
			server: 'ntp-dns'
		});
	}

	// 1. Ad blocking rule in DNS (NXDOMAIN prevents Android/Chrome REFUSED fallback to external DoH)
	if (dns_hijack) {
		push(dns_rules, {
			domain: ['use-application-dns.net'],
			action: 'predefined',
			rcode: 'NXDOMAIN'
		});
	}
	if (block_ads && has_ads_dom) {
		push(dns_rules, {
			rule_set: ['ads-merged-domains'],
			action: 'predefined',
			rcode: 'NXDOMAIN'
		});
	}

	// 2. Custom direct domains in DNS
	if (options.custom_direct_domains && length(options.custom_direct_domains) > 0) {
		let d_doms = split(trim(options.custom_direct_domains), /[,\s]+/);
		if (length(d_doms) > 0) {
			if (ipv6_proxy && options.has_ipv6 === false) {
				push(dns_rules, {
					domain_suffix: d_doms,
					query_type: ['AAAA'],
					action: 'predefined',
					rcode: 'NOERROR'
				});
			}
			push(dns_rules, {
				domain_suffix: d_doms,
				server: 'direct-dns'
			});
		}
	}

	// 3. Custom proxy domains in DNS
	if (options.custom_proxy_domains && length(options.custom_proxy_domains) > 0) {
		let p_doms = split(trim(options.custom_proxy_domains), /[,\s]+/);
		if (length(p_doms) > 0) {
			push(dns_rules, {
				domain_suffix: p_doms,
				server: 'remote-dns'
			});
		}
	}

	// 4. Domestic Iran domains in DNS
	if (bypass_iran && has_iran_dom) {
		if (ipv6_proxy && options.has_ipv6 === false) {
			push(dns_rules, {
				rule_set: ['iran-all-domains'],
				query_type: ['AAAA'],
				action: 'predefined',
				rcode: 'NOERROR'
			});
		}
		push(dns_rules, {
			rule_set: ['iran-all-domains'],
			server: 'direct-dns'
		});
	}
	if (ipv6_proxy && options.has_ipv6 === false) {
		push(dns_rules, {
			domain_suffix: ['.ir', '.lan', '.local'],
			query_type: ['AAAA'],
			action: 'predefined',
			rcode: 'NOERROR'
		});
	}
	push(dns_rules, {
		domain_suffix: ['.ir', '.lan', '.local'],
		server: 'direct-dns'
	});

	if (ipv6_proxy && !allow_proxy_v6) {
		push(dns_rules, {
			query_type: ['AAAA'],
			action: 'predefined',
			rcode: 'NOERROR'
		});
	}

	if (!disable_fakeip) {
		push(dns_rules, {
			query_type: allow_proxy_v6 ? ['A', 'AAAA'] : ['A'],
			server: 'fakeip'
		});
	}

	if (type(options.device_rules) === 'array' && length(options.device_rules) > 0) {
		dns_rules = parser.inject_device_dns_rules(dns_rules, options.device_rules, {
			direct_tag: 'direct-dns',
			remote_tag: 'remote-dns',
			fakeip_tag: !disable_fakeip ? 'fakeip' : '',
			has_ipv6: (options.has_ipv6 === true),
			ipv6_proxy: ipv6_proxy,
			allow_proxy_v6: allow_proxy_v6
		});
	}

	let is_ip_literal = function(h) {
		return !!match(h, /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) || index(h, ':') >= 0;
	};

	let parse_dns_server_spec = function(raw_val, srv_tag, is_remote) {
		let v = trim('' + (raw_val || ''));
		let scheme = '';
		let sm = match(v, /^([a-zA-Z0-9]+):\/\//);
		if (sm && length(sm) > 1) {
			scheme = lc(sm[1]);
			v = substr(v, length(sm[0]));
		}

		let path = '/dns-query';
		let slash_pos = index(v, '/');
		let host_port = v;
		if (slash_pos >= 0) {
			host_port = substr(v, 0, slash_pos);
			let p_str = substr(v, slash_pos);
			if (length(p_str) > 0) path = p_str;
		}

		let host = '';
		let port = 0;
		if (substr(host_port, 0, 1) === '[') {
			let rb = index(host_port, ']');
			if (rb > 0) {
				host = substr(host_port, 1, rb - 1);
				let after_rb = substr(host_port, rb + 1);
				if (substr(after_rb, 0, 1) === ':') port = int(substr(after_rb, 1));
			}
		} else {
			let first_c = index(host_port, ':');
			let last_c = rindex(host_port, ':');
			if (first_c >= 0 && first_c === last_c) {
				host = substr(host_port, 0, last_c);
				port = int(substr(host_port, last_c + 1));
			} else {
				host = host_port;
			}
		}
		if (length(host) === 0) host = '1.1.1.1';

		if (length(scheme) === 0) {
			scheme = is_remote ? 'https' : 'udp';
		} else if (scheme === 'http') {
			scheme = 'https';
		}

		let srv = {
			tag: srv_tag,
			type: scheme,
			server: host
		};
		if (scheme === 'https' || scheme === 'h3') {
			srv.server_port = (port > 0) ? port : 443;
			srv.path = path;
		} else if (scheme === 'tls' || scheme === 'quic') {
			srv.server_port = (port > 0) ? port : 853;
		} else if (scheme === 'tcp' || scheme === 'udp') {
			srv.server_port = (port > 0) ? port : 53;
		} else {
			srv.type = 'udp';
			srv.server_port = (port > 0) ? port : 53;
		}

		if (is_remote) {
			srv.detour = 'proxy';
		}

		if (srv.type === 'https' || srv.type === 'h3' || srv.type === 'tls' || srv.type === 'quic') {
			if (!is_ip_literal(host)) {
				srv.domain_resolver = is_remote ? 'direct-dns' : 'ntp-dns';
				srv.tls = {
					enabled: true,
					server_name: host
				};
			}
		}

		return srv;
	};

	let dns_servers = [];

	// 1. Remote DNS (DoH / DoT / DoQ / H3 / UDP / TCP for proxy resolution)
	let remote_dns_val = options.remote_dns || 'https://1.1.1.1/dns-query';
	if (options.custom_remote_dns && length(trim(options.custom_remote_dns)) > 0) {
		remote_dns_val = trim(options.custom_remote_dns);
	}
	let remote_dns_server = parse_dns_server_spec(remote_dns_val, 'remote-dns', true);
	push(dns_servers, remote_dns_server);

	// 2. Direct DNS (Domestic & local via direct WAN)
	let direct_dns_val = options.direct_dns || 'local';
	if (options.custom_direct_dns && length(trim(options.custom_direct_dns)) > 0) {
		direct_dns_val = trim(options.custom_direct_dns);
	}

	let wan_udp_ip = options.wan_dns || '';
	if (length(wan_udp_ip) === 0) {
		let auto_resolv = util.read_file('/tmp/resolv.conf.d/resolv.conf.auto');
		if (auto_resolv) {
			for (let line in split(auto_resolv, '\n')) {
				let m = match(trim(line), /^nameserver\s+([0-9\.]+)/);
				if (m && length(m) > 1 && index(m[1], '127.') !== 0 && m[1] !== '0.0.0.0') {
					wan_udp_ip = m[1];
					break;
				}
			}
		}
		if (length(wan_udp_ip) > 0) {
			let cached_dns = trim(util.read_file('/tmp/singbox/last_dns') || '');
			if (cached_dns !== wan_udp_ip) {
				util.write_file('/tmp/singbox/last_dns', wan_udp_ip);
			}
		} else {
			let last_dns = trim(util.read_file('/tmp/singbox/last_dns') || '');
			if (match(last_dns, /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/) && index(last_dns, '127.') !== 0 && last_dns !== '0.0.0.0') {
				wan_udp_ip = last_dns;
			}
		}
	}
	if (length(wan_udp_ip) === 0) wan_udp_ip = '1.1.1.1';

	let direct_dns_server = null;
	if (direct_dns_val === 'local' || direct_dns_val === 'Local' || direct_dns_val === 'wan' || direct_dns_val === 'WAN') {
		direct_dns_server = {
			tag: 'direct-dns',
			type: 'udp',
			server: wan_udp_ip,
			server_port: 53
		};
	} else {
		direct_dns_server = parse_dns_server_spec(direct_dns_val, 'direct-dns', false);
	}
	push(dns_servers, direct_dns_server);
	push(dns_servers, {
		tag: 'ntp-dns',
		type: 'udp',
		server: wan_udp_ip,
		server_port: 53
	});
	if (!disable_fakeip) {
		let fakeip_srv = {
			tag: 'fakeip',
			type: 'fakeip',
			inet4_range: '198.18.0.0/15'
		};
		if (allow_proxy_v6) fakeip_srv.inet6_range = 'fc00::/18';
		push(dns_servers, fakeip_srv);
	}

	// Ensure direct DNS server itself routes directly (prevents looping or proxying direct-dns)
	if (direct_dns_server.server && is_ip_literal(direct_dns_server.server) && direct_dns_server.server !== '127.0.0.1' && direct_dns_server.server !== '::1') {
		let is_ipv6 = index(direct_dns_server.server, ':') >= 0;
		push(rules, {
			ip_cidr: [ direct_dns_server.server + (is_ipv6 ? '/128' : '/32') ],
			outbound: 'direct'
		});
	}

	// Prevent double-proxy stalls on iOS
	push(rules, {
		domain_suffix: [
			'mask.icloud.com',
			'mask-h2.icloud.com',
			'apple-relay.fastly-edge.com',
			'apple-relay.cloudflare.com'
		],
		action: 'reject'
	});

	// If LAN IPv6 Proxy is enabled on an IPv4-only VPS node, reject proxied IPv6 cleanly so phones fail over to IPv4 in <1ms
	if (ipv6_proxy && !allow_proxy_v6) {
		push(rules, {
			ip_version: 6,
			action: 'reject'
		});
	}

	// Final match rule
	push(rules, {
		outbound: 'proxy'
	});

	if (type(options.device_rules) === 'array' && length(options.device_rules) > 0) {
		let valid_tags = {};
		for (let ob in outbounds) {
			if (ob && ob.tag) valid_tags[ob.tag] = true;
		}
		rules = parser.inject_device_route_rules(rules, options.device_rules, valid_tags, 'proxy');
	}

	let dns_strat = options.dns_strategy || 'prefer_ipv4';
	if (ipv6_proxy && dns_strat === 'ipv4_only') {
		dns_strat = 'prefer_ipv4';
	} else if (!ipv6_proxy && dns_strat !== 'prefer_ipv6') {
		dns_strat = 'ipv4_only';
	}

	let is_log_disabled = (options.log_enabled === false || options.log_enabled === '0' || options.log_level === 'off');
	let clash_api_enabled = (options.clash_api_enabled !== false && options.clash_api_enabled !== 0 && options.clash_api_enabled !== '0');
	let experimental_cfg = {
		cache_file: {
			enabled: true,
			path: '/tmp/singbox_cache.db',
			store_fakeip: !disable_fakeip,
			store_rdrc: false
		},
		debug: {
			gc_percent: mem_prof.gc_percent,
			memory_limit: mem_prof.memory_limit
		}
	};
	if (clash_api_enabled) {
		experimental_cfg.clash_api = {
			external_controller: '127.0.0.1:' + clash_api_port,
			secret: ''
		};
	}
	let conf = {
		log: {
			disabled: is_log_disabled,
			level: is_log_disabled ? 'panic' : (options.log_level || 'warn'),
			timestamp: true
		},
		experimental: experimental_cfg,
		dns: {
			servers: dns_servers,
			rules: dns_rules,
			final: 'remote-dns',
			strategy: dns_strat,
			cache_capacity: mem_prof.dns_cache_capacity
		},
		inbounds: inbounds,
		outbounds: outbounds,
		route: {
			default_domain_resolver: 'direct-dns',
			default_mark: 8228,
			rule_set: rule_sets,
			rules: rules,
			auto_detect_interface: true
		}
	};

	return conf;
};
