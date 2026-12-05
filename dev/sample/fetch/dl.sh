cd $SCRATCH/bb7/dl
while read id name; do
  [ -s "$name" ] && continue
  curl -sL -o "$name" "https://drive.usercontent.google.com/download?id=$id&export=download&confirm=t"
  echo "$name $(stat -c %s "$name")"
done < ../files.txt
echo DONE
