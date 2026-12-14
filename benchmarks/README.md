# AX23 v2 benchmark

One AX23 v2, one phone, 5 GHz QCN6122, channel 149 and HE80 in both conditions. Each run used four parallel HTTPS transfers from the phone to the Cloudflare edge, transferring 40 MB per download round and 16 MB per upload round. Router CPU usage is aggregate busy time sampled immediately around each transfer. These are Internet-path measurements from one installation.

| Median of three rounds | Wi-Fi NSS off | Wi-Fi NSS on |
| --- | ---: | ---: |
| Download | 114.1 Mbps | 241.8 Mbps |
| Upload | 95.8 Mbps | 178.5 Mbps |
| Router CPU during download | 63.3% | 17.5% |
| Router CPU during upload | 52.8% | 20.4% |

| QCN6122 firmware counter increase | Off | On |
| --- | ---: | ---: |
| TX sent | 0 | 96,769 |
| RX delivered | 0 | 50,890 |
| RX reaped | 0 | 85,556 |

All traffic samples kept the phone on the 5 GHz AP. The ON run also had an idle 2.4 GHz test AP. Signal varied from roughly −79 to −70 dBm across the samples. The [OFF CSV](wifi-nss-off.csv) and [ON CSV](wifi-nss-on.csv) contain the per-round throughput, CPU and signal measurements.

Both wired and Wi-Fi NSS were verified after reboot with the persistence fixes applied to the trial firmware. A wired transfer produced an 8,758,494-byte increase in the NSS IPv4 receive counter. The 5 GHz firmware reported 4,855 transmitted and 1,691 delivered receive packets after reboot. The packaged release was checked separately for metadata, contents and `sysupgrade -T` compatibility.
