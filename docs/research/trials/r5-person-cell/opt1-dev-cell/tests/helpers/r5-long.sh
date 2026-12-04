# In her cell: a small service and a client loop against it, for $1 seconds.
cd "$HOME" || exit 1
P=$HOME/bin/r5probe
$P serve 7070 >serve.log 2>&1 &
sp=$!
sleep 1
end=$(($(date +%s) + $1))
rounds=0
good=0
while [ $(date +%s) -lt $end ]; do
	$P client 127.0.0.1 7070 20 >>client.log 2>&1 && good=$((good + 1))
	rounds=$((rounds + 1))
	sleep 10
done
echo "rounds=$rounds good_rounds=$good server_pid=$sp"
ps -o pid,etime,command -p $sp
kill $sp
