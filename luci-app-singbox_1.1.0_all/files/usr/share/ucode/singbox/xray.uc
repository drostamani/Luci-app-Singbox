import * as util from 'singbox.util';

export function gen_xray_client(outbound, socks_port) {
	let conf = {
		log: { loglevel: 'warning' },
		inbounds: [
			{
				listen: '127.0.0.1',
				port: socks_port,
				protocol: 'socks',
				settings: { udp: true }
			}
		],
		outbounds: [outbound]
	};
	return sprintf('%J', conf);
};
