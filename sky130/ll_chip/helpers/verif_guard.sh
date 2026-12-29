#!/bin/bash
# Protects routing container $CTR: kills any other container of the EDA image when the Docker total > 10.5 GiB,
# or when one starts (< 30 s old) while $CTR is above 7.5 GiB. Exits when $CTR stops.
CTR=${CTR:-ll_chip9c}; IMG=hpretl/iic-osic-tools:2026.09; L=/Volumes/SSD/dl-croc-soc/croc_scalar_uart/verif/out/agent_light_full9c.log
gib(){ awk '{v=$1; if(v~/GiB/){sub("GiB","",v);print v}else if(v~/MiB/){sub("MiB","",v);print v/1024}else print 0}'; }
while [ "$(docker inspect -f '{{.State.Status}}' $CTR 2>/dev/null)" = running ]; do
  others=$(docker ps -q --filter "ancestor=$IMG" | grep -v "^$(docker inspect -f '{{.Id}}' $CTR | cut -c1-12)$")
  if [ -n "$others" ]; then
    S=$(docker stats --no-stream --format '{{.ID}} {{.MemUsage}}')
    tot=$(echo "$S" | awk '{print $2}' | gib | awk '{s+=$1} END{print s}')
    drt=$(docker stats --no-stream --format '{{.MemUsage}}' $CTR | gib)
    for c in $others; do
      age=$(( $(date +%s) - $(date -u -j -f '%Y-%m-%dT%H:%M:%S' "$(docker inspect -f '{{.State.StartedAt}}' $c | cut -c1-19)" +%s 2>/dev/null || date +%s) ))
      if awk -v t="$tot" 'BEGIN{exit !(t>10.5)}'; then docker kill $c >/dev/null; echo "$(date '+%F %T') GUARD killed $c: total ${tot}G" >> $L
      elif [ "$age" -lt 30 ] && awk -v d="$drt" 'BEGIN{exit !(d>7.5)}'; then docker kill $c >/dev/null; echo "$(date '+%F %T') GUARD killed new $c: routing ${drt}G" >> $L; fi
    done
  fi
  sleep 5
done
