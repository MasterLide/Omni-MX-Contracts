import { network } from "hardhat";

const { ethers } = await network.connect({
  network: "localhost",
  chainType: "l1",
});

console.log("Sending transaction using the OP chain type");

const [sender] = await ethers.getSigners();

const contractA = await ethers.getContractAt("VirtualToken","0x5FbDB2315678afecb367f032d93F642f64180aa3");
const contractAB = await contractA.balanceOf(sender.address);
const contractABc = await contractA.connect(sender).transfer(sender.address,123n);
console.log("contractAB", contractAB.toString());

console.log("Sending 1 wei from", sender.address, "to itself");

console.log("Sending L2 transaction");
const tx = await sender.sendTransaction({
  to: sender.address,
  value: 1n,
});

await tx.wait();

console.log("Transaction sent successfully");
