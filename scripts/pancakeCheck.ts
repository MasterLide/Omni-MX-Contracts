import { network } from "hardhat";

const { ethers } = await network.connect({
  network: "localhost",
  chainType: "l1",
});

console.log("Check on the localhost chain-31337 type");

const [sender] = await ethers.getSigners();

const contractA = await ethers.getContractAt("PancakeFactory","0x5FbDB2315678afecb367f032d93F642f64180aa3");
const f1 = await contractA.INIT_CODE_PAIR_HASH();

console.log(f1);

console.log("Check end");
